/* MeoFind Markdown preview runtime (depends on marked + optional mermaid) */
(function () {
  function escapeHTML(text) {
    return String(text)
      .replace(/&/g, "&amp;")
      .replace(/</g, "&lt;")
      .replace(/>/g, "&gt;")
      .replace(/"/g, "&quot;");
  }

  function configureMarked() {
    if (!window.marked) return;
    var renderer = new marked.Renderer();
    var defaultCode = renderer.code.bind(renderer);
    renderer.code = function (token) {
      var lang = (token.lang || "").trim();
      var text = token.text || "";
      if (lang === "mermaid") {
        return '<pre class="mermaid">' + escapeHTML(text) + "</pre>";
      }
      return defaultCode(token);
    };
    marked.setOptions({
      gfm: true,
      breaks: false,
      renderer: renderer
    });
  }

  var findState = {
    query: "",
    marks: [],
    index: -1
  };

  function clearMarks() {
    var marks = document.querySelectorAll("mark.md-find");
    for (var i = 0; i < marks.length; i++) {
      var mark = marks[i];
      var parent = mark.parentNode;
      if (!parent) continue;
      while (mark.firstChild) parent.insertBefore(mark.firstChild, mark);
      parent.removeChild(mark);
      parent.normalize();
    }
    findState.marks = [];
    findState.index = -1;
  }

  function walkTextNodes(root, visitor) {
    var walker = document.createTreeWalker(root, NodeFilter.SHOW_TEXT, {
      acceptNode: function (node) {
        if (!node.nodeValue || !node.nodeValue.trim()) return NodeFilter.FILTER_REJECT;
        var parent = node.parentElement;
        if (!parent) return NodeFilter.FILTER_REJECT;
        var tag = parent.tagName;
        if (tag === "SCRIPT" || tag === "STYLE") return NodeFilter.FILTER_REJECT;
        return NodeFilter.FILTER_ACCEPT;
      }
    });
    var node;
    while ((node = walker.nextNode())) visitor(node);
  }

  function applyFind(query) {
    clearMarks();
    var trimmed = String(query || "").trim();
    findState.query = trimmed;
    if (!trimmed) {
      return { count: 0, index: -1 };
    }
    var root = document.getElementById("content");
    if (!root) return { count: 0, index: -1 };
    var needle = trimmed.toLowerCase();
    // 按节点独立收集并自右向左替换，避免同一 Text 多命中时节点失效。
    walkTextNodes(root, function (textNode) {
      var value = textNode.nodeValue;
      var lower = value.toLowerCase();
      var ranges = [];
      var start = 0;
      while (start < lower.length) {
        var at = lower.indexOf(needle, start);
        if (at < 0) break;
        ranges.push({ start: at, end: at + trimmed.length });
        start = at + trimmed.length;
      }
      if (!ranges.length || !textNode.parentNode) return;
      var frag = document.createDocumentFragment();
      var cursor = 0;
      for (var i = 0; i < ranges.length; i++) {
        var range = ranges[i];
        if (range.start > cursor) {
          frag.appendChild(document.createTextNode(value.slice(cursor, range.start)));
        }
        var mark = document.createElement("mark");
        mark.className = "md-find";
        mark.textContent = value.slice(range.start, range.end);
        frag.appendChild(mark);
        cursor = range.end;
      }
      if (cursor < value.length) {
        frag.appendChild(document.createTextNode(value.slice(cursor)));
      }
      textNode.parentNode.replaceChild(frag, textNode);
    });

    findState.marks = Array.prototype.slice.call(document.querySelectorAll("mark.md-find"));
    findState.index = findState.marks.length > 0 ? 0 : -1;
    if (findState.index >= 0) {
      findState.marks[findState.index].classList.add("current");
      findState.marks[findState.index].scrollIntoView({ block: "center", inline: "nearest" });
    }
    return { count: findState.marks.length, index: findState.index };
  }

  function stepFind(backward) {
    if (!findState.marks.length) return { count: 0, index: -1 };
    findState.marks[findState.index].classList.remove("current");
    if (backward) {
      findState.index = (findState.index - 1 + findState.marks.length) % findState.marks.length;
    } else {
      findState.index = (findState.index + 1) % findState.marks.length;
    }
    var current = findState.marks[findState.index];
    current.classList.add("current");
    current.scrollIntoView({ block: "center", inline: "nearest" });
    return { count: findState.marks.length, index: findState.index };
  }

  function runMermaidIfNeeded() {
    var nodes = document.querySelectorAll("pre.mermaid");
    if (!nodes.length) return;
    function start() {
      if (!window.mermaid) return;
      try {
        var theme = document.documentElement.getAttribute("data-theme") === "dark" ? "dark" : "default";
        mermaid.initialize({ startOnLoad: false, theme: theme, securityLevel: "loose" });
        mermaid.run({ nodes: nodes });
      } catch (e) {}
    }
    if (window.mermaid) {
      start();
      return;
    }
    var attempts = 0;
    var timer = setInterval(function () {
      attempts += 1;
      if (window.mermaid || attempts > 200) {
        clearInterval(timer);
        start();
      }
    }, 25);
  }

  function slugifyHeading(text) {
    var base = String(text || "")
      .trim()
      .toLowerCase()
      .replace(/\s+/g, "-")
      .replace(/[^\w\u4e00-\u9fff\-]+/g, "");
    return base || "heading";
  }

  function ensureHeadingIds() {
    var root = document.getElementById("content");
    if (!root) return;
    var used = Object.create(null);
    var headings = root.querySelectorAll("h1,h2,h3,h4,h5,h6");
    for (var i = 0; i < headings.length; i++) {
      var el = headings[i];
      var id = el.getAttribute("id");
      if (!id) {
        id = slugifyHeading(el.textContent);
        var candidate = id;
        var n = 1;
        while (used[candidate] || document.getElementById(candidate)) {
          candidate = id + "-" + n;
          n += 1;
        }
        id = candidate;
        el.setAttribute("id", id);
      }
      used[id] = true;
    }
  }

  function getOutline() {
    ensureHeadingIds();
    var root = document.getElementById("content");
    if (!root) return [];
    var headings = root.querySelectorAll("h1,h2,h3,h4,h5,h6");
    var out = [];
    for (var i = 0; i < headings.length; i++) {
      var el = headings[i];
      var level = parseInt(el.tagName.substring(1), 10) || 1;
      out.push({
        id: el.id,
        level: level,
        title: String(el.textContent || "").trim()
      });
    }
    return out;
  }

  function scrollToHeading(id) {
    if (!id) return false;
    ensureHeadingIds();
    var el = document.getElementById(String(id));
    if (!el) return false;
    el.scrollIntoView({ block: "start", inline: "nearest", behavior: "smooth" });
    return true;
  }

  window.meofindMarkdown = {
    render: function (markdown, options) {
      options = options || {};
      configureMarked();
      var root = document.getElementById("content");
      if (!root || !window.marked) return { ok: false };
      var html = marked.parse(String(markdown || ""), { async: false });
      var prefix = "";
      if (options.truncated) {
        prefix = '<p class="truncated-hint">' + escapeHTML(options.truncatedHint || "Content truncated") + "</p>";
      }
      root.innerHTML = prefix + html;
      ensureHeadingIds();
      document.documentElement.setAttribute("data-theme", options.theme === "dark" ? "dark" : "light");
      this.setZoom(options.zoom || 1);
      runMermaidIfNeeded();
      if (findState.query) {
        return Object.assign({ ok: true }, applyFind(findState.query));
      }
      return { ok: true, count: 0, index: -1 };
    },
    setTheme: function (theme) {
      document.documentElement.setAttribute("data-theme", theme === "dark" ? "dark" : "light");
    },
    setZoom: function (scale) {
      var root = document.getElementById("content");
      if (!root) return;
      var value = Math.max(0.5, Math.min(3, Number(scale) || 1));
      root.style.zoom = String(value);
    },
    setInset: function (inset) {
      var root = document.getElementById("content");
      if (!root) return;
      var pad = Math.max(0, Number(inset) || 0);
      root.style.padding = pad + "px " + Math.max(pad, 16) + "px " + Math.max(pad + 16, 32) + "px";
    },
    find: function (query) {
      return applyFind(query);
    },
    findNext: function () {
      return stepFind(false);
    },
    findPrevious: function () {
      return stepFind(true);
    },
    clearFind: function () {
      clearMarks();
      findState.query = "";
      return { count: 0, index: -1 };
    },
    getSelection: function () {
      var selection = window.getSelection();
      if (!selection) return "";
      return String(selection.toString() || "");
    },
    getOutline: function () {
      return getOutline();
    },
    scrollToHeading: function (id) {
      return scrollToHeading(id);
    }
  };

  document.addEventListener("selectionchange", function () {
    if (!window.webkit || !window.webkit.messageHandlers || !window.webkit.messageHandlers.selectionChanged) {
      return;
    }
    var text = window.meofindMarkdown.getSelection();
    window.webkit.messageHandlers.selectionChanged.postMessage({ hasSelection: text.length > 0 });
  });

  document.addEventListener("contextmenu", function () {
    // Native menu still appears; selection is available via getSelection.
  });
})();
