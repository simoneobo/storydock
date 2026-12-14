(function () {
  var meta = {
    en: {
      title: "StoryDock – Unofficial, open-source FABA desktop alternative for macOS",
      desc: "StoryDock is an unofficial, open-source alternative to the official FABA desktop application for managing and syncing your stories onto the FABA-BOX USB stick. macOS only."
    },
    it: {
      title: "StoryDock – Alternativa open source e non ufficiale all’app desktop FABA per macOS",
      desc: "StoryDock è un’alternativa open source e non ufficiale all’applicazione desktop ufficiale FABA per gestire e sincronizzare le tue storie sulla chiavetta USB FABA-BOX. Solo macOS."
    }
  };
  var root = document.documentElement;
  var toggle = document.getElementById("lang-toggle");
  var buttons = toggle ? toggle.querySelectorAll("button[data-set-lang]") : [];
  var description = document.querySelector('meta[name="description"]');

  function setLang(lang) {
    lang = lang === "it" ? "it" : "en";
    root.setAttribute("lang", lang);
    document.title = meta[lang].title;
    if (description) description.setAttribute("content", meta[lang].desc);
    for (var i = 0; i < buttons.length; i++) {
      buttons[i].setAttribute("aria-pressed", String(buttons[i].getAttribute("data-set-lang") === lang));
    }
  }

  if (toggle) {
    toggle.hidden = false;
    for (var i = 0; i < buttons.length; i++) {
      buttons[i].addEventListener("click", function (e) {
        setLang(e.currentTarget.getAttribute("data-set-lang"));
      });
    }
  }
  setLang(/^it/i.test(navigator.language || "") ? "it" : "en");
})();
