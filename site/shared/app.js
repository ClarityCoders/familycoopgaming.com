/*
  Family Co-op Gaming - shared page logic for every look.

  Reads window.FCG_DATA (written by tools/FreeGameOfTheWeek.ps1 into site/data/games.js)
  and fills elements marked with data-fcg="field":

    Inside [data-fcg-scope="featured"]  -> the next upcoming free game (or the current one)
    [data-fcg-list="now"] + <template id="fcg-now-card">  -> other games free right now
    [data-fcg="updated"]  -> when the data was last refreshed

  Fields: title, price, price-raw, about, link (href), image (src), image-tall (src),
          starts, ends, start-day, end-day, status, cd-label, cd-d, cd-h, cd-m, cd-s, cd-text
  The scope element also gets a class: is-upcoming / is-live / is-over.
*/
(function () {
  "use strict";

  var data = window.FCG_DATA || {};
  var list = function (x) { return Array.isArray(x) ? x : x ? [x] : []; };
  var games = list(data.freeNow).concat(list(data.comingNext)).map(function (g) {
    return Object.assign({}, g, { start: new Date(g.startUtc), end: new Date(g.endUtc) });
  });

  var now = function () { return new Date(); };
  var fmt = function (d) {
    return d.toLocaleString("en-US", { weekday: "short", month: "short", day: "numeric", hour: "numeric", minute: "2-digit" });
  };
  var weekday = function (d) { return d.toLocaleDateString("en-US", { weekday: "long" }); };
  var pad = function (n) { return String(n).padStart(2, "0"); };

  function each(root, field, fn) {
    root.querySelectorAll('[data-fcg="' + field + '"]').forEach(fn);
    if (root.matches && root.matches('[data-fcg="' + field + '"]')) fn(root);
  }

  function fill(root, g) {
    each(root, "title", function (el) { el.textContent = g.title; });
    each(root, "price", function (el) { el.textContent = g.normalPrice ? "Normally " + g.normalPrice : "Always free"; });
    each(root, "price-raw", function (el) { el.textContent = g.normalPrice || "$0"; });
    each(root, "about", function (el) { el.textContent = g.about || ""; });
    each(root, "link", function (el) { el.href = g.link; });
    each(root, "image", function (el) { if (g.image) { el.src = g.image; el.alt = g.title + " key art"; } });
    each(root, "image-tall", function (el) { var u = g.imageTall || g.image; if (u) { el.src = u; el.alt = g.title + " cover art"; } });
    each(root, "starts", function (el) { el.textContent = fmt(g.start); });
    each(root, "ends", function (el) { el.textContent = fmt(g.end); });
    each(root, "start-day", function (el) { el.textContent = weekday(g.start); });
    each(root, "end-day", function (el) { el.textContent = weekday(g.end); });
  }

  // Live countdowns: every bound scope re-renders once a second.
  var live = [];
  function tick() {
    var t = now();
    live.forEach(function (b) {
      var g = b.game, root = b.root, target, label, status, state;
      if (t < g.start) { state = "is-upcoming"; target = g.start; label = "Free in"; status = "Free " + weekday(g.start); }
      else if (t < g.end) { state = "is-live"; target = g.end; label = "Ends in"; status = "Free right now"; }
      else { state = "is-over"; target = t; label = "Offer ended"; status = "Offer ended"; }
      root.classList.remove("is-upcoming", "is-live", "is-over");
      root.classList.add(state);

      var ms = Math.max(0, target - t);
      var d = Math.floor(ms / 864e5), h = Math.floor(ms / 36e5) % 24, m = Math.floor(ms / 6e4) % 60, s = Math.floor(ms / 1e3) % 60;
      each(root, "status", function (el) { el.textContent = status; });
      each(root, "cd-label", function (el) { el.textContent = label; });
      each(root, "cd-d", function (el) { el.textContent = d; });
      each(root, "cd-h", function (el) { el.textContent = pad(h); });
      each(root, "cd-m", function (el) { el.textContent = pad(m); });
      each(root, "cd-s", function (el) { el.textContent = pad(s); });
      each(root, "cd-text", function (el) {
        el.textContent = state === "is-over" ? "Offer ended" : (d ? d + "d " : "") + pad(h) + "h " + pad(m) + "m";
      });
    });
  }

  function bind(root, g) { fill(root, g); live.push({ root: root, game: g }); }

  // Featured = the next game that hasn't started yet; otherwise whatever is free now.
  var t0 = now();
  var upcoming = games.filter(function (g) { return g.start > t0; }).sort(function (a, b) { return a.start - b.start; });
  var current = games.filter(function (g) { return g.start <= t0 && t0 < g.end; }).sort(function (a, b) { return a.end - b.end; });
  var featured = upcoming[0] || current[0];

  document.querySelectorAll('[data-fcg-scope="featured"]').forEach(function (root) {
    if (featured) bind(root, featured);
    else root.classList.add("is-empty");
  });

  var others = current.filter(function (g) { return g !== featured; });
  var tpl = document.getElementById("fcg-now-card");
  document.querySelectorAll('[data-fcg-list="now"]').forEach(function (box) {
    if (!tpl) return;
    others.forEach(function (g) {
      var card = tpl.content.firstElementChild.cloneNode(true);
      box.appendChild(card);
      bind(card, g);
    });
  });
  document.querySelectorAll('[data-fcg-section="now"]').forEach(function (sec) {
    sec.hidden = others.length === 0;
  });

  if (data.generatedUtc) {
    var gen = new Date(data.generatedUtc);
    document.querySelectorAll('[data-fcg="updated"]').forEach(function (el) {
      el.textContent = gen.toLocaleDateString("en-US", { weekday: "short", month: "short", day: "numeric" });
    });
  }

  tick();
  setInterval(tick, 1000);
})();
