/*
 * Typora 图片工具（本地注入版）
 * 1. 双击正文图片：打开全屏查看器。滚轮以光标为中心缩放，按住拖动平移，
 *    双击画面 / Esc / 右上角 × 关闭。
 * 2. 单击图片选中，Ctrl+C 复制图片原图（位图）到剪贴板，而不是复制
 *    ![](xxx) 这样的 Markdown 文本。
 *
 * 依赖 Typora 暴露的 window.reqnode（Electron 渲染进程 require）。
 */
(function () {
  'use strict';

  if (window.__typoraImageToolsLoaded) return;
  window.__typoraImageToolsLoaded = true;

  var VIEWER_ID = 'ty-image-viewer';
  var TOAST_ID = 'ty-image-toast';
  var SELECTED_CLASS = 'ty-image-selected';

  var selectedImage = null;
  var selectionHintShown = false;
  var toastTimer = null;

  // ------------------------------------------------------------------
  // 小工具
  // ------------------------------------------------------------------

  function reqnode(id) {
    try {
      return window.reqnode ? window.reqnode(id) : null;
    } catch (e) {
      return null;
    }
  }

  function getElectron() {
    try {
      var electron = reqnode('electron');
      if (electron && electron.clipboard && electron.nativeImage) return electron;
    } catch (e) { /* ignore */ }
    return null;
  }

  function closest(node, selector) {
    if (!node || node.nodeType !== 1 || !node.closest) return null;
    return node.closest(selector);
  }

  function isViewerOpen() {
    var viewer = document.getElementById(VIEWER_ID);
    return !!(viewer && viewer.classList.contains('is-open'));
  }

  // 只处理正文里的图片，排除查看器自身、代码块、源码模式等
  function getEditorImage(target) {
    var img = closest(target, 'img');
    if (!img) return null;
    if (closest(img, '#' + VIEWER_ID)) return null;
    if (!closest(img, '#write')) return null;
    if (closest(img, '.CodeMirror, .md-fences, .md-rawblock, .md-mathblock, .md-diagram')) return null;
    return img;
  }

  function isTextInput(el) {
    if (!el) return false;
    var tag = (el.tagName || '').toLowerCase();
    if (tag === 'input' || tag === 'textarea' || tag === 'select') return true;
    if (closest(el, '.CodeMirror, .md-rawblock, .md-math-editor, .ty-input, .modal')) return true;
    return false;
  }

  function showToast(message, duration) {
    var toast = document.getElementById(TOAST_ID);
    if (!toast) {
      toast = document.createElement('div');
      toast.id = TOAST_ID;
      toast.className = 'ty-image-toast';
      document.body.appendChild(toast);
    }
    toast.textContent = message;
    toast.classList.add('is-visible');
    clearTimeout(toastTimer);
    toastTimer = setTimeout(function () {
      toast.classList.remove('is-visible');
    }, duration || 1800);
  }

  // ------------------------------------------------------------------
  // 单击选中图片 + Ctrl+C 复制原图
  // ------------------------------------------------------------------

  function clearSelectedImage() {
    if (selectedImage) {
      selectedImage.classList.remove(SELECTED_CLASS);
      selectedImage = null;
    }
  }

  function selectImage(img) {
    if (selectedImage === img) return;
    clearSelectedImage();
    selectedImage = img;
    img.classList.add(SELECTED_CLASS);
    if (!selectionHintShown) {
      selectionHintShown = true;
      showToast('已选中图片，按 Ctrl+C 可复制原图');
    }
  }

  function localPathFromSrc(src) {
    var url = reqnode('url');
    if (!url || !url.fileURLToPath) return null;

    try {
      if (/^file:/i.test(src)) return url.fileURLToPath(src);
    } catch (e) { /* ignore */ }

    // 已经是 Windows 绝对路径
    if (/^[a-zA-Z]:[\\/]/.test(src) || /^\\\\/.test(src)) return src;

    // 相对路径：按当前文档地址补全
    try {
      var abs = new URL(src, document.baseURI);
      if (abs.protocol === 'file:') return url.fileURLToPath(abs.href);
    } catch (e) { /* ignore */ }

    return null;
  }

  // 把页面上已经显示出来的图片画到 canvas，作为兜底（SVG / 自定义协议等）
  function rasterizeImageElement(img) {
    try {
      var width = img.naturalWidth || img.width;
      var height = img.naturalHeight || img.height;
      if (!width || !height) return null;
      var canvas = document.createElement('canvas');
      canvas.width = width;
      canvas.height = height;
      var ctx = canvas.getContext('2d');
      ctx.drawImage(img, 0, 0, width, height);
      return canvas.toDataURL('image/png');
    } catch (e) {
      return null;
    }
  }

  function buildNativeImage(img, electron) {
    var src = img.currentSrc || img.getAttribute('src') || '';
    if (!src) return null;

    var nativeImage = electron.nativeImage;

    try {
      if (/^data:image\//i.test(src)) {
        var fromData = nativeImage.createFromDataURL(src);
        if (fromData && !fromData.isEmpty()) return fromData;
      } else {
        var filePath = localPathFromSrc(src);
        if (filePath) {
          var fromPath = nativeImage.createFromPath(filePath);
          if (fromPath && !fromPath.isEmpty()) return fromPath;
        }
      }
    } catch (e) {
      console.warn('[Typora Image Tools] 读取图片失败:', e);
    }

    // 兜底：从当前已渲染的 <img> 取像素
    var dataUrl = rasterizeImageElement(img);
    if (dataUrl) {
      try {
        var fromCanvas = nativeImage.createFromDataURL(dataUrl);
        if (fromCanvas && !fromCanvas.isEmpty()) return fromCanvas;
      } catch (e) { /* ignore */ }
    }

    return null;
  }

  function isPlainTextSelection() {
    var sel = window.getSelection();
    if (!sel) return false;
    if (sel.isCollapsed) return false;
    return sel.toString().trim().length > 0;
  }

  // Typora 点击图片时，会把图片自己的 alt/源码文本一起选中
  // （DOM 选区非折叠，文本就是“图片说明”）。这种选区要当成“选中了图片”，
  // 不能当成普通文字复制，否则 Ctrl+C 复制出来的是 ![说明](路径)。
  function selectionInsideImage(img) {
    var sel = window.getSelection();
    if (!sel || !sel.rangeCount) return false;
    if (sel.isCollapsed) return false;

    var container = img.closest('.md-image') || img.parentElement;
    if (!container) return false;

    var anchor = sel.anchorNode;
    var focus = sel.focusNode;
    if (!anchor || !focus) return false;

    return container.contains(anchor) && container.contains(focus);
  }

  // 尝试复制当前选中的图片，成功返回 true
  function copySelectedImage() {
    if (isViewerOpen() || !selectedImage || !selectedImage.isConnected) return false;
    if (isTextInput(document.activeElement)) return false;
    if (isPlainTextSelection() && !selectionInsideImage(selectedImage)) return false;

    var electron = getElectron();
    if (!electron) return false;

    var image = buildNativeImage(selectedImage, electron);
    if (!image) return false;

    try {
      electron.clipboard.writeImage(image);
    } catch (e) {
      console.warn('[Typora Image Tools] 写入剪贴板失败:', e);
      return false;
    }

    var size = image.getSize();
    var width = selectedImage.naturalWidth || size.width;
    var height = selectedImage.naturalHeight || size.height;
    showToast('已复制图片 ' + width + ' × ' + height);
    return true;
  }

  // 点击图片即选中；点击正文其他位置则取消选中
  document.addEventListener('mousedown', function (event) {
    var img = getEditorImage(event.target);
    if (img) {
      selectImage(img);
      return;
    }
    if (closest(event.target, '#write') && !closest(event.target, '.md-image')) {
      clearSelectedImage();
    }
  }, true);

  // Ctrl+C 优先拦截，避免 Typora 复制成 Markdown
  window.addEventListener('keydown', function (event) {
    if (!(event.ctrlKey || event.metaKey) || event.altKey || event.shiftKey) return;
    var key = (event.key || '').toLowerCase();
    if (key !== 'c' && event.keyCode !== 67) return;
    if (copySelectedImage()) {
      event.preventDefault();
      event.stopImmediatePropagation();
    }
  }, true);

  // 菜单“复制”/右键复制等也会走 copy 事件
  document.addEventListener('copy', function (event) {
    if (copySelectedImage()) {
      event.preventDefault();
      event.stopImmediatePropagation();
    }
  }, true);

  // ------------------------------------------------------------------
  // 全屏图片查看器：光标锚定缩放 + 拖动平移
  // ------------------------------------------------------------------

  var viewer = null;
  var viewerImage = null;
  var zoomLabel = null;
  var viewerSuppressClickUntil = 0;
  var lastImageMouseDown = { image: null, time: 0, x: 0, y: 0 };
  var vState = {
    scale: 1,
    tx: 0,
    ty: 0,
    naturalWidth: 0,
    naturalHeight: 0,
    dragging: false,
    moved: false,
    startX: 0,
    startY: 0,
    startTx: 0,
    startTy: 0
  };

  function clamp(value, min, max) {
    return Math.min(max, Math.max(min, value));
  }

  function buildViewer() {
    if (viewer) return;

    viewer = document.createElement('div');
    viewer.id = VIEWER_ID;
    viewer.className = 'ty-image-viewer';
    viewer.setAttribute('aria-hidden', 'true');

    viewer.innerHTML = [
      '<img class="ty-image-viewer-img" alt="">',
      '<div class="ty-image-viewer-toolbar">',
      '  <button type="button" class="ty-image-viewer-btn" data-action="actual" title="实际大小">1:1</button>',
      '  <button type="button" class="ty-image-viewer-btn" data-action="fit" title="适应窗口">适应</button>',
      '  <span class="ty-image-viewer-zoom">100%</span>',
      '  <button type="button" class="ty-image-viewer-btn ty-image-viewer-close" data-action="close" title="关闭">×</button>',
      '</div>',
      '<div class="ty-image-viewer-hint">滚轮缩放（以光标为中心） · 按住拖动平移 · 双击 / Esc 关闭</div>'
    ].join('');

    document.body.appendChild(viewer);

    viewerImage = viewer.querySelector('.ty-image-viewer-img');
    zoomLabel = viewer.querySelector('.ty-image-viewer-zoom');

    viewerImage.addEventListener('dragstart', function (event) {
      event.preventDefault();
    });

    viewer.addEventListener('click', function (event) {
      // 忽略“双击打开查看器”时尾随的那次 click，避免刚打开就关上
      if (Date.now() < viewerSuppressClickUntil) return;

      var action = event.target && event.target.getAttribute
        ? event.target.getAttribute('data-action')
        : null;

      if (action === 'close') {
        closeViewer();
        event.preventDefault();
        return;
      }
      if (action === 'actual') {
        setActualSize();
        event.preventDefault();
        return;
      }
      if (action === 'fit') {
        fitViewer();
        event.preventDefault();
        return;
      }
      // 空白处单击不关闭，避免拖动/误点时突然退出；关闭请用双击、Esc 或右上角 ×
    });

    viewer.addEventListener('dblclick', function (event) {
      // 双击任何位置都关闭（工具栏按钮除外）
      if (closest(event.target, '.ty-image-viewer-toolbar')) return;
      closeViewer();
      event.preventDefault();
    });

    viewer.addEventListener('wheel', function (event) {
      event.preventDefault();
      event.stopPropagation();

      var delta = event.deltaY;
      if (!delta) return;

      // 触控板 / 滚轮统一按指数缩放，手感更线性
      var factor = Math.exp(-delta * 0.0015);
      if (event.deltaMode === 1) factor = Math.exp(-delta * 0.05);
      zoomAt(event.clientX, event.clientY, factor);
    }, { passive: false });

    viewer.addEventListener('mousedown', function (event) {
      if (event.button !== 0) return;
      if (closest(event.target, '.ty-image-viewer-toolbar')) return;

      vState.dragging = true;
      vState.moved = false;
      vState.startX = event.clientX;
      vState.startY = event.clientY;
      vState.startTx = vState.tx;
      vState.startTy = vState.ty;
      viewer.classList.add('is-dragging');
      event.preventDefault();
    });

    window.addEventListener('mousemove', function (event) {
      if (!vState.dragging) return;
      var dx = event.clientX - vState.startX;
      var dy = event.clientY - vState.startY;
      if (Math.abs(dx) + Math.abs(dy) > 3) vState.moved = true;
      vState.tx = vState.startTx + dx;
      vState.ty = vState.startTy + dy;
      applyTransform();
      event.preventDefault();
    });

    window.addEventListener('mouseup', function () {
      if (!vState.dragging) return;
      vState.dragging = false;
      viewer.classList.remove('is-dragging');
    });

    window.addEventListener('blur', function () {
      if (!vState.dragging) return;
      vState.dragging = false;
      if (viewer) viewer.classList.remove('is-dragging');
    });

    window.addEventListener('resize', function () {
      if (isViewerOpen()) fitViewer();
    });

    window.addEventListener('keydown', function (event) {
      if (!isViewerOpen()) return;
      if (event.key === 'Escape' || event.keyCode === 27) {
        event.preventDefault();
        event.stopImmediatePropagation();
        closeViewer();
      }
    }, true);
  }

  function applyTransform() {
    if (!viewerImage) return;
    viewerImage.style.transform = 'translate3d(' +
      vState.tx + 'px,' + vState.ty + 'px,0) scale(' + vState.scale + ')';
    if (zoomLabel) {
      zoomLabel.textContent = Math.round(vState.scale * 100) + '%';
    }
  }

  function zoomAt(cx, cy, factor) {
    var oldScale = vState.scale;
    var newScale = clamp(oldScale * factor, 0.02, 40);
    if (Math.abs(newScale - oldScale) < 0.0001) return;

    // 让光标下的那个像素保持不动
    vState.tx = cx - (cx - vState.tx) * (newScale / oldScale);
    vState.ty = cy - (cy - vState.ty) * (newScale / oldScale);
    vState.scale = newScale;
    applyTransform();
  }

  function fitViewer() {
    if (!viewerImage || !vState.naturalWidth || !vState.naturalHeight) return;

    var padding = 56;
    var vw = window.innerWidth;
    var vh = window.innerHeight;
    var scale = Math.min(
      (vw - padding * 2) / vState.naturalWidth,
      (vh - padding * 2) / vState.naturalHeight,
      1
    );
    scale = clamp(scale, 0.02, 1);

    vState.scale = scale;
    vState.tx = (vw - vState.naturalWidth * scale) / 2;
    vState.ty = (vh - vState.naturalHeight * scale) / 2;
    applyTransform();
  }

  function setActualSize() {
    if (!viewerImage || !vState.naturalWidth || !vState.naturalHeight) return;
    var vw = window.innerWidth;
    var vh = window.innerHeight;
    vState.scale = 1;
    // 1:1 时让图片中心对准窗口中心
    vState.tx = (vw - vState.naturalWidth) / 2;
    vState.ty = (vh - vState.naturalHeight) / 2;
    applyTransform();
  }

  function openViewer(img) {
    buildViewer();

    vState.naturalWidth = img.naturalWidth || img.width || 0;
    vState.naturalHeight = img.naturalHeight || img.height || 0;
    vState.scale = 1;
    vState.tx = 0;
    vState.ty = 0;
    vState.dragging = false;
    vState.moved = false;

    viewerImage.src = img.currentSrc || img.src;
    viewerSuppressClickUntil = Date.now() + 400;
    viewer.classList.add('is-open');
    viewer.setAttribute('aria-hidden', 'false');
    document.documentElement.classList.add('ty-image-viewer-open');

    var doFit = function () {
      vState.naturalWidth = viewerImage.naturalWidth || vState.naturalWidth;
      vState.naturalHeight = viewerImage.naturalHeight || vState.naturalHeight;
      fitViewer();
    };

    if (viewerImage.complete && viewerImage.naturalWidth) {
      doFit();
    } else {
      viewerImage.addEventListener('load', doFit, { once: true });
    }
  }

  function closeViewer() {
    if (!viewer || !viewer.classList.contains('is-open')) return;
    viewer.classList.remove('is-open');
    viewer.setAttribute('aria-hidden', 'true');
    document.documentElement.classList.remove('ty-image-viewer-open');
    vState.dragging = false;
    viewer.classList.remove('is-dragging');

    setTimeout(function () {
      if (!viewer.classList.contains('is-open')) {
        viewerImage.removeAttribute('src');
      }
    }, 220);
  }

  // 双击正文图片打开查看器。
  // 放到 window 捕获阶段，避免被 Typora 编辑器的 dblclick 处理抢先拦截。
  window.addEventListener('dblclick', function (event) {
    if (isViewerOpen()) return;
    var img = getEditorImage(event.target);
    if (!img) return;
    event.preventDefault();
    event.stopPropagation();
    // 避免双击选中文字
    var selection = window.getSelection();
    if (selection && selection.removeAllRanges) selection.removeAllRanges();
    openViewer(img);
  }, true);

  // 兜底：某些情况下 Typora 会把 dblclick 吃掉，这里用两次 mousedown 自己判断
  window.addEventListener('mousedown', function (event) {
    if (event.button !== 0 || isViewerOpen()) return;
    var img = getEditorImage(event.target);
    if (!img) {
      lastImageMouseDown.image = null;
      return;
    }

    var now = Date.now();
    var last = lastImageMouseDown;
    var isDouble = last.image === img &&
      (now - last.time) < 500 &&
      Math.abs(event.clientX - last.x) < 8 &&
      Math.abs(event.clientY - last.y) < 8;

    if (isDouble) {
      lastImageMouseDown.image = null;
      event.preventDefault();
      event.stopPropagation();
      openViewer(img);
      return;
    }

    lastImageMouseDown = { image: img, time: now, x: event.clientX, y: event.clientY };
  }, true);

  // 暴露少量接口，方便排查问题或以后扩展
  window.__tyImageTools = {
    open: openViewer,
    close: closeViewer,
    select: selectImage,
    clearSelection: clearSelectedImage,
    copySelected: copySelectedImage,
    getSelected: function () { return selectedImage; },
    isViewerOpen: isViewerOpen,
    getViewerState: function () {
      return {
        scale: vState.scale,
        tx: vState.tx,
        ty: vState.ty,
        naturalWidth: vState.naturalWidth,
        naturalHeight: vState.naturalHeight
      };
    }
  };
})();
