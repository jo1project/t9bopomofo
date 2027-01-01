(function () {
  var html = document.documentElement;
  var catsEnabled = true;
  var demoTimer = null;

  var keyZhuyin = {
    "1": "ㄅㄉㄚ",
    "2": "ㄍㄐㄞ",
    "3": "ㄓㄗㄢㄦ",
    "4": "ㄆㄊㄛ",
    "5": "ㄎㄑㄟ",
    "6": "ㄔㄘㄣㄧ",
    "7": "ㄇㄋㄜ",
    "8": "ㄏㄒㄠㄡ",
    "9": "ㄕㄙㄤㄨ",
    "0": "ㄈㄌㄝ",
    "v": "ㄖㄥㄩ",
  };

  // Real mathematically exact T9 Zhuyin lookup sequences matching ZhuyinPhoneLayout.swift
  var dict = {
    "8696861": ["想一下", "項一下"],
    "869": ["想", "像", "項", "向", "鄉"],
    "8696": ["想一", "星期"],
    "572": ["可愛", "客氣"],
    "57": ["可", "客", "科", "課", "刻"],
    "7876": ["貓咪", "毛衣", "秘密"],
    "78": ["貓", "沒", "每", "某", "後", "好"],
    "7688": ["你好", "剛好"],
    "76": ["你", "咪", "泥", "迷", "呢"],
    "383": ["早安", "這樣"],
    "3672": ["珍奶", "真愛"],
    "89160260": ["蝴蝶結"],
    "89": ["互", "虎", "護", "書", "說"],
    "1": ["吧", "巴", "大", "的", "打"],
    "2": ["個", "給", "就", "加", "愛"],
    "3": ["這", "在", "早", "之", "兒"],
    "4": ["他", "她", "天", "跑", "我"],
    "5": ["看", "可", "快", "去", "請"],
    "6": ["吃", "超", "一", "很", "你"],
    "7": ["嗎", "沒", "你", "貓", "呢"],
    "8": ["好", "和", "下", "想", "有"],
    "9": ["是", "時", "上", "我", "五"],
    "0": ["了", "啦", "來", "分", "也"],
    "v": ["人", "日", "用", "魚", "雨"],
  };

  var defaultCandidates = ["想一下", "可愛", "貓咪", "早安", "珍奶", "你好"];
  var seq = "";
  var committedText = "";

  var preeditEl = document.getElementById("kbPreedit");
  var pillsEl = document.getElementById("kbPills");
  var typedEl = document.getElementById("typedText");
  var overlayEl = document.getElementById("kbOverlay");
  var kbShell = document.getElementById("kbShell");

  function setTheme(theme) {
    var safe = theme === "classic-dark" || theme === "y2k" ? theme : "classic-light";
    html.setAttribute("data-kb-theme", safe);
    document.querySelectorAll(".theme-tab[data-set-theme]").forEach(function (btn) {
      var active = btn.getAttribute("data-set-theme") === safe;
      btn.classList.toggle("active", active);
      btn.setAttribute("aria-selected", active ? "true" : "false");
    });
  }

  function formatPreedit(s) {
    var out = "";
    for (var i = 0; i < s.length; i++) {
      var ch = s[i];
      out += keyZhuyin[ch] ? keyZhuyin[ch][0] : ch;
    }
    return out;
  }

  function lookupCandidates(s) {
    if (!s) return defaultCandidates;
    if (dict[s]) return dict[s];
    for (var len = s.length - 1; len >= 1; len--) {
      var pref = s.slice(0, len);
      if (dict[pref]) return dict[pref];
    }
    var last = s[s.length - 1];
    return dict[last] || defaultCandidates;
  }

  function renderKeyboardState() {
    if (typedEl) {
      typedEl.textContent = committedText;
    }
    if (preeditEl) {
      preeditEl.textContent = formatPreedit(seq);
    }
    if (!pillsEl) return;
    pillsEl.innerHTML = "";
    var list = lookupCandidates(seq);
    list.forEach(function (word, idx) {
      var btn = document.createElement("button");
      btn.type = "button";
      btn.className = "kb-pill" + (idx === 0 ? " is-top" : "");
      btn.textContent = word;
      btn.addEventListener("click", function () {
        committedText += word;
        seq = "";
        renderKeyboardState();
      });
      pillsEl.appendChild(btn);
    });
  }

  function miniCatSVG(isY2K, isStrike) {
    if (isY2K) {
      return (
        '<svg viewBox="-46 -50 92 60" width="62" height="48">' +
        '<path d="M-6,-20 C-18,-36 -34,-42 -40,-34 C-44,-26 -35,-16 -10,-14 Z" fill="#FFB4E2" stroke="#6D3058" stroke-width="2.2"/>' +
        '<path d="M6,-20 C18,-36 34,-42 40,-34 C44,-26 35,-16 10,-14 Z" fill="#FFB4E2" stroke="#6D3058" stroke-width="2.2"/>' +
        '<path d="M-8,-14 C-20,-13 -29,-8 -26,-2 C-24,3 -14,2 -7,-6 Z" fill="#DFB8FF" stroke="#6D3058" stroke-width="2"/>' +
        '<path d="M8,-14 C20,-13 29,-8 26,-2 C24,3 14,2 7,-6 Z" fill="#DFB8FF" stroke="#6D3058" stroke-width="2"/>' +
        '<path d="M-15,-4 C-19,-14 -18,-28 -14,-39 C-9,-40 -6,-35 -4,-35 L4,-35 C6,-35 9,-40 14,-39 C18,-28 19,-14 15,-4 Z" fill="#F5A94C" stroke="#4A3528" stroke-width="2.4" stroke-linejoin="round"/>' +
        '<path d="M-17,-18 L17,-18 L19,-4 Q0,0 -19,-4 Z" fill="#FFA0D3" stroke="#4A3528" stroke-width="2"/>' +
        '<path d="M0,-16 C-4,-19 -7,-17 -6,-13 C-5,-11 -2,-12 0,-14 C2,-12 5,-11 6,-13 C7,-17 4,-19 0,-16 Z" fill="#F24DA6" stroke="#8A1A59" stroke-width="1.2"/>' +
        '<circle cx="-5" cy="-26" r="2.2" fill="#4A3528"/>' +
        '<circle cx="6" cy="-26" r="2.2" fill="#4A3528"/>' +
        '<path d="M-2,-22 Q0.5,-19.5 3,-22" fill="none" stroke="#4A3528" stroke-width="1.8" stroke-linecap="round"/>' +
        (isStrike ? '<rect x="10" y="-22" width="16" height="7" rx="3.5" fill="#F5A94C" stroke="#4A3528" stroke-width="2"/>' : "") +
        "</svg>"
      );
    }
    return (
      '<svg viewBox="-32 -50 64 60" width="52" height="46">' +
      '<path d="M-15,-4 C-19,-14 -18,-28 -14,-39 C-9,-40 -6,-35 -4,-35 L4,-35 C6,-35 9,-40 14,-39 C18,-28 19,-14 15,-4 Z" fill="#FFFDF7" stroke="#4A3528" stroke-width="2.5" stroke-linejoin="round"/>' +
      '<path d="M-17,-30 C-18,-38 -13,-41 -7,-35 C-6,-30 -9,-26 -16,-26 Z" fill="#F0923E"/>' +
      '<path d="M6,-36 C12,-41 17,-37 16,-28 C12,-27 8,-29 6,-36 Z" fill="#6B4938"/>' +
      '<path d="M-17,-18 L17,-18 L15,-4 L-15,-4 Z" fill="#C6BEB2" stroke="#4A3528" stroke-width="2"/>' +
      '<path d="M-16,-18 L-7,-18 L17,-7 L14,-4 L-17,-11 Z" fill="#EE8D28" stroke="#4A3528" stroke-width="1.8"/>' +
      '<circle cx="-5" cy="-26" r="2.2" fill="#4A3528"/>' +
      '<circle cx="6" cy="-26" r="2.2" fill="#4A3528"/>' +
      '<path d="M-2,-22 Q0.5,-19.5 3,-22" fill="none" stroke="#4A3528" stroke-width="1.8" stroke-linecap="round"/>' +
      (isStrike ? '<rect x="10" y="-22" width="16" height="7" rx="3.5" fill="#FFFDF7" stroke="#4A3528" stroke-width="2"/>' : "") +
      "</svg>"
    );
  }

  function spawnCatFeedback(keyBtn) {
    if (!catsEnabled || !overlayEl || !kbShell) return;
    if (window.matchMedia && window.matchMedia("(prefers-reduced-motion: reduce)").matches) return;

    var shellRect = kbShell.getBoundingClientRect();
    var keyRect = keyBtn.getBoundingClientRect();
    var cx = keyRect.left - shellRect.left + keyRect.width / 2;
    var cy = keyRect.top - shellRect.top + keyRect.height / 2;
    var isY2K = html.getAttribute("data-kb-theme") === "y2k";

    var cat = document.createElement("div");
    cat.className = "cat-pop";
    var offsetX = cx > shellRect.width * 0.65 ? -36 : 36;
    var catX = Math.min(Math.max(cx + offsetX, 34), shellRect.width - 34);
    var catY = Math.max(cy + 14, 48);
    cat.style.left = catX + "px";
    cat.style.top = catY + "px";
    cat.innerHTML = miniCatSVG(isY2K, true);
    overlayEl.appendChild(cat);
    window.setTimeout(function () { cat.remove(); }, 580);

    if (isY2K) {
      var colors = ["#F24DA6", "#FF8DC7", "#FFC2E2"];
      for (var i = 0; i < 3; i++) {
        var h = document.createElement("div");
        h.className = "heart-pop";
        h.style.left = cx + "px";
        h.style.top = (cy - 4) + "px";
        h.style.setProperty("--dx", (Math.random() * 44 - 22).toFixed(0) + "px");
        h.style.setProperty("--dy", (30 + Math.random() * 26).toFixed(0) + "px");
        h.style.setProperty("--rot", (Math.random() * 34 - 17).toFixed(0) + "deg");
        var col = colors[i % colors.length];
        h.innerHTML = '<svg viewBox="-10 -10 20 20" width="16" height="16"><path d="M0,7 C-2,5 -8,1 -8,-3 C-8,-6.5 -5.5,-8.5 -3,-8.5 C-1.4,-8.5 -0.3,-7.4 0,-6.2 C0.3,-7.4 1.4,-8.5 3,-8.5 C5.5,-8.5 8,-6.5 8,-3 C8,1 2,5 0,7 Z" fill="' + col + '" stroke="#8A1A59" stroke-width="1.4"/></svg>';
        overlayEl.appendChild(h);
        window.setTimeout((function (el) { return function () { el.remove(); }; })(h), 650);
      }
    }
  }

  function pressKey(keyId, keyBtn) {
    if (keyBtn) {
      keyBtn.classList.add("is-pressed");
      window.setTimeout(function () { keyBtn.classList.remove("is-pressed"); }, 120);
      spawnCatFeedback(keyBtn);
    }

    if (keyId === "bs") {
      if (seq.length > 0) {
        seq = seq.slice(0, -1);
      } else if (committedText.length > 0) {
        committedText = committedText.slice(0, -1);
      }
    } else if (keyId === "space") {
      committedText += seq ? lookupCandidates(seq)[0] : " ";
      seq = "";
    } else if (keyId === "enter") {
      if (seq) {
        committedText += lookupCandidates(seq)[0];
        seq = "";
      } else {
        committedText += " ";
      }
    } else if (keyId === "period") {
      if (seq) {
        committedText += lookupCandidates(seq)[0];
        seq = "";
      }
      committedText += "。";
    } else if (keyId === "num") {
      committedText += "123";
    } else if (keyId.indexOf("tone") === 0) {
      // Visual pulse only in mini demo
    } else if (keyZhuyin[keyId]) {
      if (seq.length >= 10) seq = "";
      seq += keyId;
    }
    renderKeyboardState();
  }

  function runDemoSequence(code) {
    if (demoTimer) {
      window.clearInterval(demoTimer);
      demoTimer = null;
    }
    seq = "";
    renderKeyboardState();
    var idx = 0;
    demoTimer = window.setInterval(function () {
      if (idx >= code.length) {
        window.clearInterval(demoTimer);
        demoTimer = null;
        return;
      }
      var k = code[idx++];
      var btn = document.querySelector('.kb-key[data-key="' + k + '"]');
      pressKey(k, btn);
    }, 240);
  }

  document.querySelectorAll(".theme-tab[data-set-theme]").forEach(function (btn) {
    btn.addEventListener("click", function () {
      setTheme(btn.getAttribute("data-set-theme"));
    });
  });

  var catBtn = document.getElementById("catToggle");
  if (catBtn) {
    catBtn.addEventListener("click", function () {
      catsEnabled = !catsEnabled;
      catBtn.setAttribute("aria-pressed", catsEnabled ? "true" : "false");
      catBtn.textContent = catsEnabled ? "敲鍵貓咪：開" : "敲鍵貓咪：關";
    });
  }

  document.querySelectorAll(".kb-key[data-key]").forEach(function (btn) {
    btn.addEventListener("click", function () {
      pressKey(btn.getAttribute("data-key"), btn);
    });
  });

  document.querySelectorAll(".demo-chip[data-seq]").forEach(function (chip) {
    chip.addEventListener("click", function () {
      runDemoSequence(chip.getAttribute("data-seq"));
    });
  });

  var clearBtn = document.getElementById("chatClear");
  if (clearBtn) {
    clearBtn.addEventListener("click", function () {
      seq = "";
      committedText = "";
      renderKeyboardState();
    });
  }

  // Lightbox modal for enlarging screenshots and GIFs
  var lb = document.getElementById("lightbox");
  var lbImg = document.getElementById("lightboxImg");
  var lbCap = document.getElementById("lightboxCap");
  var lbClose = document.getElementById("lightboxClose");

  function closeLightbox() {
    if (!lb) return;
    lb.hidden = true;
    document.body.style.overflow = "";
  }

  document.querySelectorAll("[data-lightbox]").forEach(function (trigger) {
    trigger.addEventListener("click", function () {
      if (!lb || !lbImg || !lbCap) return;
      var src = trigger.getAttribute("data-lightbox");
      var cap = trigger.getAttribute("data-cap") || "";
      lbImg.src = src;
      lbImg.alt = cap;
      lbCap.textContent = cap;
      lb.hidden = false;
      document.body.style.overflow = "hidden";
    });
  });

  if (lbClose) lbClose.addEventListener("click", closeLightbox);
  if (lb) {
    lb.addEventListener("click", function (e) {
      if (e.target === lb) closeLightbox();
    });
  }
  document.addEventListener("keydown", function (e) {
    if (e.key === "Escape") closeLightbox();
  });

  setTheme("classic-light");
  if (preeditEl && pillsEl) {
    seq = "8696861";
    renderKeyboardState();
  }
})();
