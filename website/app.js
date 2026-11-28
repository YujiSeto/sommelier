(function () {
  "use strict";

  var config = window.SOMMELIER_SITE || {};

  function setLinks(selector, url) {
    if (!url) return;
    document.querySelectorAll(selector).forEach(function (link) {
      link.href = url;
    });
  }

  setLinks("[data-github]", config.github);
  setLinks("[data-releases]", config.releases);
  setLinks("[data-sponsors]", config.sponsors);

  // Buy Me a Coffee is only shown once a real page URL is configured.
  var bmc = config.buyMeACoffee;
  document.querySelectorAll("[data-bmc]").forEach(function (link) {
    if (bmc) {
      link.href = bmc;
      link.hidden = false;
    } else {
      link.remove();
    }
  });

  // Copy the one-line installer.
  var copyButton = document.getElementById("copy-button");
  var command = document.getElementById("install-command");
  if (copyButton && command) {
    copyButton.addEventListener("click", function () {
      var text = command.textContent.trim();
      var done = function () {
        copyButton.textContent = "Copied";
        window.setTimeout(function () { copyButton.textContent = "Copy"; }, 1800);
      };
      if (navigator.clipboard && navigator.clipboard.writeText) {
        navigator.clipboard.writeText(text).then(done, function () {});
      } else {
        var area = document.createElement("textarea");
        area.value = text;
        document.body.appendChild(area);
        area.select();
        try { document.execCommand("copy"); done(); } catch (e) {}
        area.remove();
      }
    });
  }

  // Mobile navigation.
  var menu = document.getElementById("menu-button");
  var nav = document.getElementById("nav");
  if (menu && nav) {
    menu.addEventListener("click", function () {
      var open = nav.classList.toggle("open");
      menu.setAttribute("aria-expanded", open ? "true" : "false");
      menu.textContent = open ? "Close" : "Menu";
    });
    nav.querySelectorAll("a").forEach(function (link) {
      link.addEventListener("click", function () {
        nav.classList.remove("open");
        menu.setAttribute("aria-expanded", "false");
        menu.textContent = "Menu";
      });
    });
  }

  // Header border after scrolling.
  var header = document.querySelector(".site-header");
  var onScroll = function () {
    if (header) header.classList.toggle("scrolled", window.scrollY > 8);
  };
  onScroll();
  window.addEventListener("scroll", onScroll, { passive: true });

  var year = document.getElementById("year");
  if (year) year.textContent = String(new Date().getFullYear());
})();
