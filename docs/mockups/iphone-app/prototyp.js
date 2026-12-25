(function () {
  "use strict";
  var FPS = 24, A = 16 / 9, Z = 9 / 16, MAX = 3;
  var W = Math.min(1, Z / A), H = Math.min(1, A / Z);
  var IC = {"auto":"<svg class=\"i\" viewBox=\"0 0 24 24\" aria-hidden=\"true\"><path d=\"M3 8V5a2 2 0 0 1 2-2h3M16 3h3a2 2 0 0 1 2 2v3M21 16v3a2 2 0 0 1-2 2h-3M8 21H5a2 2 0 0 1-2-2v-3\"/><circle cx=\"12\" cy=\"9.5\" r=\"2.5\"/><path d=\"M7.5 17c.6-2.6 2.3-4 4.5-4s3.9 1.4 4.5 4\"/></svg>","manuell":"<svg class=\"i\" viewBox=\"0 0 24 24\" aria-hidden=\"true\"><path d=\"M12 3v18M3 12h18M12 3 9.5 5.5M12 3l2.5 2.5M12 21l-2.5-2.5M12 21l2.5-2.5M3 12l2.5-2.5M3 12l2.5 2.5M21 12l-2.5-2.5M21 12l-2.5 2.5\"/></svg>","beweg":"<svg class=\"i\" viewBox=\"0 0 24 24\" aria-hidden=\"true\"><rect x=\"2.5\" y=\"9\" width=\"5.5\" height=\"9.5\" rx=\"1.2\"/><rect x=\"13.5\" y=\"3.5\" width=\"8\" height=\"15\" rx=\"1.5\" stroke-dasharray=\"2.6 2.6\"/><path d=\"M10 14h7M14.7 11.5l2.5 2.5-2.5 2.5\"/></svg>","pause":"<svg class=\"i\" viewBox=\"0 0 24 24\" aria-hidden=\"true\"><path d=\"M8.5 5.5v13M15.5 5.5v13\" stroke-width=\"3\"/></svg>","play":"<svg class=\"i\" viewBox=\"0 0 24 24\" aria-hidden=\"true\"><path d=\"M8 5.5v13l10.5-6.5z\" fill=\"currentColor\"/></svg>","rand":"<svg class=\"i\" viewBox=\"0 0 24 24\" aria-hidden=\"true\"><path d=\"M20 4v16M4 12h11M11 8l4 4-4 4\"/></svg>","pixel":"<svg class=\"i\" viewBox=\"0 0 24 24\" aria-hidden=\"true\"><rect x=\"4\" y=\"4\" width=\"16\" height=\"16\" rx=\"1\"/><path d=\"M4 12h16M12 4v16\"/></svg>","weit":"<svg class=\"i\" viewBox=\"0 0 24 24\" aria-hidden=\"true\"><rect x=\"3\" y=\"4.5\" width=\"18\" height=\"15\" rx=\"2\"/></svg>","ganz":"<svg class=\"i\" viewBox=\"0 0 24 24\" aria-hidden=\"true\"><rect x=\"2.5\" y=\"5.5\" width=\"19\" height=\"13\" rx=\"1.8\"/><path d=\"M8.8 5.5v13M15.2 5.5v13\"/></svg>","hoch":"<svg class=\"i\" viewBox=\"0 0 24 24\" aria-hidden=\"true\"><rect x=\"7\" y=\"3\" width=\"10\" height=\"18\" rx=\"1.8\"/></svg>","schere":"<svg class=\"i\" viewBox=\"0 0 24 24\" aria-hidden=\"true\"><circle cx=\"6\" cy=\"6.5\" r=\"2.6\"/><circle cx=\"6\" cy=\"17.5\" r=\"2.6\"/><path d=\"M8.3 7.9 20 16.5M8.3 16.1 20 7.5\"/></svg>","alle":"<svg class=\"i\" viewBox=\"0 0 24 24\" aria-hidden=\"true\"><rect x=\"3\" y=\"7\" width=\"8\" height=\"13\" rx=\"1.4\"/><path d=\"M7 4.5h7a1.4 1.4 0 0 1 1.4 1.4V17M11.5 2h7A1.4 1.4 0 0 1 20 3.4V14\"/></svg>","wdh":"<svg class=\"i\" viewBox=\"0 0 24 24\" aria-hidden=\"true\"><path d=\"M17 2.5 20.5 6 17 9.5M20.5 6H8a4.5 4.5 0 0 0-4.5 4.5v1M7 21.5 3.5 18 7 14.5M3.5 18H16a4.5 4.5 0 0 0 4.5-4.5v-1\"/></svg>","minus":"<svg class=\"i\" viewBox=\"0 0 24 24\" aria-hidden=\"true\"><rect x=\"3\" y=\"7\" width=\"18\" height=\"10\" rx=\"1.5\"/><path d=\"M9.5 12h5M12 9.5 14.5 12 12 14.5\"/></svg>"};
  var FRAGE = "<svg class=\"stift\" viewBox=\"0 0 26 26\" role=\"img\" aria-label=\"Autoframe war unsicher\"><path class=\"h\" d=\"M7.200 8.200C7.600 4.600 10.200 3 13 3.200c3.200.2 5 2.200 4.800 4.700-.2 3.300-4.900 3.700-5 7.600M12.600 21.300l.2.300\"/><path class=\"v\" d=\"M7.200 8.200C7.600 4.600 10.200 3 13 3.200c3.200.2 5 2.200 4.800 4.700-.2 3.300-4.900 3.700-5 7.600M12.600 21.300l.2.300\"/></svg>";
  var B = [[0, 76], [76, 172], [172, 234], [234, 284], [284, 356], [356, 423], [423, 519], [519, 591], [591, 663]];
  // Was Autoframe findet, wenn man es startet [x, y, Größe], dazu Bewegung [Start, Ende] und Hinweis ("?" unsicher, "b" Bewegung möglich)
  var V = [
    [[.62, .5, 1], [[.45, .5, 1], [.62, .42, .7]], "?", "Zwei Personen, nur eine passt ins Bild"],
    [[.445, .5, 1], [[.445, .5, 1], [.445, .62, .62]], "b"],
    [[.41, .5, 1], [[.41, .5, 1], [.41, .5, .75]], ""],
    [[.565, .5, 1], [[.565, .5, 1], [.565, .45, .75]], ""],
    [[.45, .5, 1], [[.22, .5, .9], [.73, .5, .9]], "?", "Drei Personen, nur eine passt ins Bild"],
    [[.575, .5, 1], [[.575, .5, 1], [.575, .45, .75]], ""],
    [[.35, .5, 1], [[.35, .5, 1], [.79, .47, .66]], "b"],
    [[.51, .5, 1], [[.51, .5, 1], [.51, .55, .7]], ""],
    [[.47, .5, 1], [[.47, .5, 1], [.7, .45, .75]], ""]
  ];
  var $ = function (id) { return document.getElementById(id); };
  var pt = function (p) { return { cx: p[0], cy: p[1], s: p[2] }; }, kopie = function (x) { return JSON.parse(JSON.stringify(x)); };
  // Jeder Shot beginnt mit dem Ausschnitt in der Mitte. eigen = einzeln geändert, dann lässt "Alle" ihn in Ruhe.
  function frisch(i, a, b) { var v = V[i], m = [.5, .5, 1]; return { v: i, a: a, b: b, eigen: false, modus: "manuell", f: 1, m: { auto: [pt(v[0]), pt(v[0])], manuell: [pt(m), pt(m)], schwenk: null } }; }
  var S = V.map(function (_, i) { return frisch(i, B[i][0], B[i][1]); });
  // wahl: null = ganze Bewegung, 0 = Start, 1 = Ende. Bewegung zeigt von sich aus das ganze Bild mit beiden Boxen.
  var cur = 0, alle = false, wahl = null, sichtF = "fertig", sichtB = "ganz", laeuft = false, schleife = false, film = false, app = "", frame = 0, zurueck = [], vor = [], farbe = "#fff", bilder = {}, blatt = null;

  // Die eine Formel: gespeicherte Punkte bleiben, begrenzt wird nur das Ergebnis.
  function wirksam(P, f) {
    var s = Math.min(1, P.s / f), w = W * s, h = H * s;
    return { cx: Math.min(1 - w / 2, Math.max(w / 2, P.cx)), cy: Math.min(1 - h / 2, Math.max(h / 2, P.cy)), w: w, h: h, s: s };
  }
  function kurve(t) { return t * t * t * (t * (6 * t - 15) + 10); }
  function ausschnitt(sh, k, n) {
    var m = sh.m[sh.modus], a = wirksam(m[0], sh.f), b = wirksam(m[1], sh.f), e = n > 1 ? kurve(k / (n - 1)) : 0;
    return { cx: a.cx + (b.cx - a.cx) * e, cy: a.cy + (b.cy - a.cy) * e, w: a.w + (b.w - a.w) * e, h: a.h + (b.h - a.h) * e };
  }
  function fest(sh) { return sh.modus !== "schwenk"; }
  function sicht() { return fest(S[cur]) ? sichtF : sichtB; }
  function anzahl() { return S[cur].b - S[cur].a; }
  function ende() { return S[S.length - 1].b; }
  function kNow() { return Math.max(0, Math.min(anzahl() - 1, frame - S[cur].a)); }
  function shotBei(n) { for (var i = 0; i < S.length; i++) if (n < S[i].b) return i; return S.length - 1; }
  function ziele() { return alle ? S.map(function (_, i) { return i; }).filter(function (i) { return !S[i].eigen; }) : [cur]; }
  function begrenzt(sh) {
    if (fest(sh)) return false;
    return sh.m[sh.modus].some(function (P) { var e = wirksam(P, sh.f); return P.s / sh.f > 1.0005 || Math.abs(e.cx - P.cx) > .002 || Math.abs(e.cy - P.cy) > .002; });
  }
  function fmin(sh) { var m = sh.m[sh.modus]; return Math.min(m[0].s, m[1].s); }


  // Zoom wirkt auf die ganze Bewegung oder, wenn gewählt, nur auf Start oder Ende.
  function wert(sh) { return wahl === null ? sh.f : sh.f / sh.m[sh.modus][wahl].s; }
  function tief(sh) { return wahl === null ? fmin(sh) : 1; }
  function setzWert(z) {
    z = Math.min(MAX, Math.max(tief(S[cur]), z)); if (Math.abs(z - 1) < .035) z = 1;
    if (wahl !== null) { S[cur].m[S[cur].modus][wahl].s = S[cur].f / z; S[cur].eigen = true; }
    else ziele().forEach(function (i) { S[i].f = Math.max(z, fmin(S[i])); if (!alle) S[i].eigen = true; });
  }
  function normal() {
    var sh = S[cur], alt = stand();
    if (wahl === null) ziele().forEach(function (i) { S[i].f = Math.max(1, fmin(S[i])); }); else sh.m[sh.modus][wahl].s = sh.f;
    if (stand() !== alt) { zurueck.push(alt); vor = []; toast("Zoom zurückgesetzt"); } alles();
  }

  function stand() { return JSON.stringify([S, cur, alle]); }
  function merken() { zurueck.push(stand()); if (zurueck.length > 100) zurueck.shift(); vor = []; }
  function laden(von, nach) { if (!von.length) return; nach.push(stand()); var x = JSON.parse(von.pop()); S = x[0]; alle = x[2]; wahl = null; cur = x[1]; if (frame < S[cur].a || frame >= S[cur].b) sprung(S[cur].a); alles(); }

  var cv = $("cv"), cx = cv.getContext("2d"), mc = $("mc"), mx = mc.getContext("2d"), v = $("v"), q = $("quelle"), bu = $("buehne"), bereit = false;
  function quelle() { return bereit ? v : $("k" + S[cur].v); }
  function setz(el, r) { el.style.left = (r.cx - r.w / 2) * 100 + "%"; el.style.top = (r.cy - r.h / 2) * 100 + "%"; el.style.width = r.w * 100 + "%"; el.style.height = r.h * 100 + "%"; }
  function strich(r, b, d) { mx.setLineDash(d || []); mx.lineWidth = b; mx.strokeStyle = farbe; mx.strokeRect((r.cx - r.w / 2) * mc.width + b / 2, (r.cy - r.h / 2) * mc.height + b / 2, r.w * mc.width - b, r.h * mc.height - b); }

  // Die Abspielleiste zeigt den Shot oder das ganze Video. In "Bewegung" bleibt sie beim Shot, dort liegen Start und Ende.
  function ganzesVideo() { return film && fest(S[cur]); }
  function malen() {
    var sh = S[cur], n = anzahl(), k = kNow(), r = ausschnitt(sh, k, n), src = quelle(), dpr = 2, ganz = sicht() === "ganz";
    var sw = src.videoWidth || src.naturalWidth || 800, shh = src.videoHeight || src.naturalHeight || 450;
    var bw = Math.round(cv.clientWidth * dpr), bh = Math.round(cv.clientHeight * dpr);
    if (cv.width !== bw || cv.height !== bh) { cv.width = bw; cv.height = bh; }
    cx.imageSmoothingQuality = "high"; cx.clearRect(0, 0, bw, bh);
    var x = q.offsetLeft * dpr, y = q.offsetTop * dpr, w = q.offsetWidth * dpr, h = q.offsetHeight * dpr;
    if (ganz) cx.drawImage(src, x, y, w, h);
    else { // außerhalb des Rahmens bleibt es schwarz
      var fw = w / r.w, fh = h / r.h; cx.save(); cx.beginPath(); cx.rect(x, y, w, h); cx.clip();
      cx.drawImage(src, x - (r.cx - r.w / 2) * fw, y - (r.cy - r.h / 2) * fh, fw, fh); cx.restore();
    }
    // Übersicht in der Ecke: nur beim Verschieben im fertigen Bild
    if (!ganz && bu.classList.contains("zieht")) {
      mx.drawImage(src, 0, 0, mc.width, mc.height); mx.fillStyle = "rgba(0,0,0,.6)"; mx.beginPath(); mx.rect(0, 0, mc.width, mc.height);
      mx.rect((r.cx - r.w / 2) * mc.width, (r.cy - r.h / 2) * mc.height, r.w * mc.width, r.h * mc.height); mx.fill("evenodd");
      if (!fest(sh)) { strich(wirksam(sh.m.schwenk[0], sh.f), 1.5); strich(wirksam(sh.m.schwenk[1], sh.f), 1.5, [5, 4]); }
      strich(r, 3.5);
    }
    $("bi").style.width = (ganzesVideo() ? frame / (ende() - 1) : k / (n - 1)) * 100 + "%";
    if (ganz) setz($("jetzt"), r);
  }

  function rahmen() {
    var sh = S[cur], f = fest(sh), a = wirksam(sh.m[sh.modus][0], sh.f), b = wirksam(sh.m[sh.modus][1], sh.f), g = sicht() === "ganz";
    [["ra", g], ["rb", g && !f], ["jetzt", g && !f], ["ta", !f], ["ga", !f], ["rf", !g], ["tf", wahl !== null]].forEach(function (x) { $(x[0]).hidden = !x[1]; });
    $("tf").textContent = wahl === 0 ? "Start" : "Ende";
    $("linie").style.display = g && !f ? "" : "none"; $("maske").parentNode.style.display = g ? "" : "none";
    if (!g) return;
    setz($("ra"), a); setz($("rb"), b);
    $("maske").setAttribute("d", loecher(f ? [a] : [a, b]));
    var d = "M" + a.cx * 1600 + " " + a.cy * 900 + "L" + b.cx * 1600 + " " + b.cy * 900; $("l1").setAttribute("d", d); $("l2").setAttribute("d", d);
   
    // Liegen beide Mitten fast aufeinander, rücken die Griffe auseinander
    var eng = !f && Math.hypot((a.cx - b.cx) * q.offsetWidth, (a.cy - b.cy) * q.offsetHeight) < 38; $("ga").style.transform = eng ? "translateY(-20px)" : ""; $("gb").style.transform = eng ? "translateY(20px)" : "";
    $("ta").className = "tag" + (wahl === 0 ? " an" : ""); $("tb").className = "tag" + (wahl === 1 ? " an" : "");
  }
  function loecher(rs) {
    // Fläche außerhalb der Vereinigung in senkrechte Streifen zerlegen
    var xs = [0, 1]; rs.forEach(function (r) { xs.push(r.cx - r.w / 2, r.cx + r.w / 2); }); xs.sort(function (p, q) { return p - q; });
    var d = "";
    for (var i = 0; i + 1 < xs.length; i++) {
      var l = Math.max(0, xs[i]), r = Math.min(1, xs[i + 1]); if (r - l < 1e-6) continue;
      var y = 0, m = (l + r) / 2;
      rs.filter(function (q) { return q.cx - q.w / 2 < m && q.cx + q.w / 2 > m; }).map(function (q) { return [q.cy - q.h / 2, q.cy + q.h / 2]; }).sort(function (p, q) { return p[0] - q[0]; }).concat([[1, 1]]).forEach(function (iv) {
        if (iv[0] > y) d += "M" + l * 100 + " " + y * 100 + "H" + r * 100 + "V" + iv[0] * 100 + "H" + l * 100 + "z"; y = Math.max(y, iv[1]);
      });
    }
    return d;
  }

  function regler() {
    var sh = S[cur], lo = tief(sh), z = wert(sh), p = function (f) { return Math.max(0, Math.min(1, Math.log(f / lo) / Math.log(MAX / lo))) * 100; };
    $("griff").style.left = $("zf").style.width = p(z) + "%";
    var t = z.toFixed(1).replace(".", ",") + "×"; $("zw").textContent = t; $("zc").firstChild.textContent = t; $("zc").hidden = Math.abs(z - 1) < .01 && !bu.classList.contains("zoomt"); $("regler").setAttribute("aria-valuetext", t);
    $("eng").style.width = (fest(sh) || wahl !== null ? 0 : p(Math.max(sh.m.schwenk[0].s, sh.m.schwenk[1].s))) + "%";
    $("wer").innerHTML = wahl === null ? IC.weit : '<span class="wer">' + (wahl ? "Ende" : "Start") + "</span>";
  }


  // Über dem Bild steht nur, was man gerade wissen muss
  function meldung() {
    var sh = S[cur], px = Math.round(1214 * wirksam(sh.m[sh.modus][wahl === null ? 1 : wahl], sh.f).s / 2) * 2, h = "";
    if (alle) h = "<span>" + (sh.eigen ? "Shot " + (cur + 1) + " hast du einzeln geändert, er bleibt so." : "Verschiebt den Ausschnitt im ganzen Video. Shots, die du einzeln geändert hast, bleiben.") + "</span>";
    else if (begrenzt(sh)) h = IC.rand + "<span>Am Bildrand gekürzt</span>";
    else if (px < 1080 && wert(sh) > 1.05 && (fest(sh) || wahl !== null)) h = IC.pixel + "<span>Wird weicher: " + px + " statt 1080 Pixel breit</span>";
    else if (V[sh.v][2] === "?" && sh.modus === "auto") h = FRAGE + "<span>" + V[sh.v][3] + "</span>";
    else if (!fest(sh) && !sh.gezogen && sicht() === "ganz") h = "<span>Zieh Start und Ende dorthin, wo du sie haben willst. Mit zwei Fingern änderst du die Größe.</span>";
    $("meldung").innerHTML = h; $("meldung").hidden = !h; $("meldung").style.textAlign = /<svg/.test(h) ? "" : "center";
  }

  // Shot-Leiste und Übersicht zeigen dieselben Kacheln
  function kachel(i, art) {
    var b = document.createElement("button"); b.className = "thumb"; b.setAttribute("aria-label", "Shot " + (i + 1)); b.setAttribute("data-dc-id", art + (i + 1));
    b.innerHTML = '<span class="bild"><canvas width="' + (art === "shot-" ? 84 : 164) + '" height="' + (art === "shot-" ? 150 : 292) + '"></canvas></span><span class="nr"><b>' + (i + 1) + "</b></span>";
    b.addEventListener("click", function () { if (am && art !== "shot-") return; geh(i); zeigUebersicht(false); }); return b;
  }
  function kachelBild(b, i) {
    var sh = S[i], c = b.querySelector("canvas"), r = wirksam(sh.m[sh.modus][0], sh.f), im = bilder[sh.a] || $("k" + sh.v), iw = im.naturalWidth || im.width;
    if (iw) c.getContext("2d").drawImage(im, (r.cx - r.w / 2) * iw, (r.cy - r.h / 2) * iw / A, r.w * iw, r.h * iw / A, 0, 0, c.width, c.height);
    b.querySelectorAll(".m,.stift").forEach(function (e) { e.remove(); });
    var mitte = sh.modus === "manuell" && !sh.eigen; // unverändert braucht kein Zeichen
    b.querySelector(".bild").insertAdjacentHTML("beforeend", (mitte ? "" : '<span class="m">' + IC[sh.modus === "schwenk" ? "beweg" : sh.modus] + "</span>") + (sh.modus === "auto" && V[sh.v][2] === "?" ? FRAGE : ""));
  }
  function kacheln() { var L = $("leiste").children; S.forEach(function (_, i) { kachelBild(L[i], i); }); }
  function bogen() {
    var L = $("leiste");
    if (L.children.length !== S.length) { L.innerHTML = ""; S.forEach(function (_, i) { L.appendChild(kachel(i, "shot-")); }); }
    kacheln();
    S.forEach(function (_, i) { L.children[i].classList.toggle("an", i === cur); });
    var c = L.children[cur]; L.scrollLeft = c.offsetLeft - L.offsetLeft - 104;
    if (!$("ueb").hidden) uebersicht();
  }
  function uebersicht() {
    var L = $("uebbogen"); L.innerHTML = ""; var auto = S.filter(function (s) { return s.modus === "auto"; }).length, uns = S.filter(function (s) { return s.modus === "auto" && V[s.v][2] === "?"; }).length;
    S.forEach(function (sh, i) { var b = kachel(i, "ueb-shot-"); b.querySelector(".nr").insertAdjacentHTML("beforeend", "<span>" + zeit(sh.b - sh.a) + "</span>"); kachelBild(b, i); L.appendChild(b); });
    $("uebundo").disabled = !zurueck.length;
    $("uebtext").innerHTML = auto ? "Autoframe hat den Ausschnitt gesetzt." + (uns ? " Bei <b>?</b> war es unsicher." : "") : S.some(function (s) { return s.eigen; }) ? "Tippe auf einen Shot, wenn der Ausschnitt dort woanders hin soll." : "Der Ausschnitt sitzt überall in der Mitte. Tippe auf einen Shot, wenn er dort woanders hin soll.";
    pult();
  }
  function zeigUebersicht(an) { $("ueb").hidden = !an; if (an) { spiel(false); alles(); } }
  function zeit(n) { return (n / FPS).toFixed(1).replace(".", ",") + " s"; }

  function alles() {
    var sh = S[cur], g = sicht() === "ganz", b = !fest(sh) && !alle;
    farbe = getComputedStyle(document.documentElement).getPropertyValue("--accent").trim() || farbe;
    $("titel").innerHTML = alle ? "Alle Shots" : "Shot " + (cur + 1) + " <small>von " + S.length + "</small>"; $("nr2").textContent = cur + 1;
    var gv = ganzesVideo(); $("spanne").hidden = b; $("zeit").textContent = zeit(gv ? ende() : anzahl());
    $("bahn").querySelectorAll("b,u").forEach(function (e) { e.remove(); });
    if (gv) $("bahn").insertAdjacentHTML("afterbegin", '<u style="left:' + sh.a / ende() * 100 + "%;width:" + (sh.b - sh.a) / ende() * 100 + '%"></u>');
    if (gv) S.slice(1).forEach(function (s) { $("bahn").insertAdjacentHTML("beforeend", '<b style="left:' + s.a / ende() * 100 + '%"></b>'); });
    $("ps").hidden = $("pe").hidden = $("um").hidden = !b; $("ps").className = wahl === 0 ? "an" : ""; $("pe").className = wahl === 1 ? "an" : "";
    q.className = g ? "quelle" : "ziel"; q.style.width = g ? "min(100cqw,177.78cqh)" : ""; q.style.aspectRatio = g ? "16/9" : "";
    $("mini").hidden = g; $("wechsel").setAttribute("data-dc-id", g ? "ansicht-fertig" : "ansicht-ganz"); $("wechsel").setAttribute("aria-label", g ? "Fertiges Bild zeigen" : "Ganzes Bild zeigen"); $("wechsel").innerHTML = g ? IC.hoch : IC.ganz;
    var modus = sh.modus; if (alle) { var z = ziele(); modus = z.length && z.every(function (i) { return S[i].modus === "auto"; }) ? "auto" : "manuell"; }
    Array.prototype.forEach.call($("modi").children, function (el) {
      var m = el.dataset.dcId.slice(6), an = m === modus; el.className = an ? "an" : ""; el.setAttribute("aria-pressed", an); el.disabled = alle && m === "schwenk"; el.style.opacity = el.disabled ? .35 : "";
      var p = el.querySelector(".punkt"); if (p) p.remove(); if (m === "schwenk" && !alle && sh.modus === "auto" && V[sh.v][2] === "b") el.insertAdjacentHTML("beforeend", '<span class="punkt" title="Bewegung möglich"></span>');
    });
    $("undo").disabled = !zurueck.length; $("redo").disabled = !vor.length; $("prev").disabled = cur === 0 && !alle; $("next").disabled = cur === S.length - 1 && !alle;
    $("pause").innerHTML = laeuft ? IC.pause : IC.play; $("pause").setAttribute("aria-label", laeuft ? "Pause" : "Abspielen");
    $("schleife").setAttribute("aria-checked", schleife);
    var zeigApp = app && !g; bu.classList.toggle("mitapp", !!zeigApp); ["tiktok", "instagram", "facebook", "youtube"].forEach(function (k) { $("ui-" + k).hidden = !zeigApp || k !== app; }); $("appwahl").hidden = g; $("appwahl").classList.toggle("an", !!app); if (g) $("appmenue").hidden = true;
    bogen(); rahmen(); regler(); meldung(); malen();
  }

  var warte = null, warteT;
  function sprung(n) { frame = n; if (!bereit) return; warte = n; clearTimeout(warteT); warteT = setTimeout(function () { warte = null; }, 600); v.currentTime = (n + .5) / FPS; }
  function spiel(an) { laeuft = an; if (bereit) { if (an) v.play().catch(function () {}); else v.pause(); } }
  function setzAlle(an) { alle = an; wahl = null; if (an && !fest(S[cur])) { cur = Math.max(0, S.findIndex(fest)); sprung(S[cur].a); } }
  function geh(i) { cur = i; alle = false; wahl = null; sprung(S[i].a); alles(); }
  function stell(i) { wahl = i; spiel(false); sprung(i ? S[cur].b - 1 : S[cur].a); }
  function waehle(i) { if (wahl === i) wahl = null; else stell(i); alles(); }
  function toast(t) { var e = $("toast"); e.textContent = t; e.hidden = false; clearTimeout(toast.t); toast.t = setTimeout(function () { e.hidden = true; }, 2400); }

  // Bewegung beginnt mit dem Ausschnitt, den der Shot gerade hat; die Endbox liegt daneben, damit man beide greifen kann
  function bewegung(sh) {
    if (sh.m.schwenk) return;
    if (sh.modus === "auto") { sh.m.schwenk = V[sh.v][1].map(pt); return; }
    var P = wirksam(sh.m.manuell[0], sh.f), s = P.s * sh.f;
    sh.m.schwenk = [{ cx: P.cx, cy: P.cy, s: s }, { cx: P.cx + (P.cx < .5 ? .27 : -.27), cy: P.cy, s: s * .8 }];
  }
  function setzModus(m) {
    ziele().forEach(function (i) { var sh = S[i]; if (m === "schwenk") bewegung(sh); if (m === "manuell" && sh.modus === "auto") sh.m.manuell = kopie(sh.m.auto); sh.modus = m; sh.f = Math.max(sh.f, fmin(sh)); if (!alle) sh.eigen = true; });
    wahl = null;
  }

  // Ziehen, Zwei-Finger-Zoom, Doppeltipp: gleich in beiden Ansichten
  var fing = {}, zug = null, tipp = 0, tippOrt = [0, 0];
  function abstand() { var k = Object.keys(fing), a = fing[k[0]], b = fing[k[1]]; return Math.hypot(a[0] - b[0], a[1] - b[1]); }
  function mal() { rahmen(); regler(); meldung(); malen(); if (alle) kacheln(); }
  // Welche Box liegt unter dem Finger? null = daneben, dann bewegen sich beide
  function box(e) {
    if (fest(S[cur]) || sicht() !== "ganz") return null;
    var r = q.getBoundingClientRect(), x = (e.clientX - r.left) / r.width, y = (e.clientY - r.top) / r.height, sh = S[cur], best = null, nah = 9;
    [["ga", 0], ["gb", 1]].forEach(function (g) {
      var P = wirksam(sh.m.schwenk[g[1]], sh.f), k = $(g[0]).getBoundingClientRect(), d = Math.hypot(e.clientX - k.left - 17, e.clientY - k.top - 17) / r.width;
      if ((Math.abs(x - P.cx) < P.w / 2 && Math.abs(y - P.cy) < P.h / 2 || d < .06) && d < nah) { nah = d; best = g[1]; }
    });
    return best;
  }
  bu.addEventListener("pointerdown", function (e) {
    if (e.target.closest("button,.lauf")) return;
    try { bu.setPointerCapture(e.pointerId); } catch (_) {} fing[e.pointerId] = [e.clientX, e.clientY]; e.preventDefault();
    if (Object.keys(fing).length === 2) { zug = { art: "zoom", d: abstand(), f: wert(S[cur]), alt: zug && zug.alt || stand(), weit: true }; bu.classList.add("zieht", "zoomt"); mal(); return; }
    var zweiter = Date.now() - tipp < 320 && Math.hypot(e.clientX - tippOrt[0], e.clientY - tippOrt[1]) < 40;
    zug = { art: zweiter ? "daumen" : "zieh", x: e.clientX, y: e.clientY, f: wert(S[cur]), alt: stand(), weit: false, box: box(e) };
  });
  bu.addEventListener("pointermove", function (e) {
    if (!fing[e.pointerId] || !zug) return; fing[e.pointerId] = [e.clientX, e.clientY];
    var sh = S[cur];
    if (zug.art === "zoom") { if (Object.keys(fing).length === 2) { setzWert(zug.f * abstand() / zug.d); mal(); } return; }
    var dx = e.clientX - zug.x, dy = e.clientY - zug.y;
    // Mit einem Daumen: zweimal tippen, halten und ziehen
    if (zug.art === "daumen") { if (!zug.weit && Math.abs(dy) < 6) return; if (!zug.weit) { zug.weit = true; bu.classList.add("zieht", "zoomt"); } setzWert(zug.f * Math.exp(dy / 160)); mal(); return; }
    if (!zug.weit) {
      if (Math.hypot(dx, dy) < 5) return; zug.weit = true; bu.classList.add("zieht");
      if (zug.box !== null) stell(zug.box);
      ziele().forEach(function (i) { var s = S[i]; if (s.modus === "auto") { s.m.manuell = kopie(s.m.auto); s.modus = "manuell"; } if (!alle) s.eigen = true; });
      if (!fest(sh)) sh.gezogen = true; alles();
      zug.p = {}; ziele().forEach(function (i) { zug.p[i] = S[i].m[S[i].modus].map(function (P) { return wirksam(P, S[i].f); }); }); zug.r = ausschnitt(sh, kNow(), anzahl());
    }
    var bx = q.getBoundingClientRect(), tx, ty;
    if (sicht() === "ganz") { tx = dx / bx.width; ty = dy / bx.height; } else { tx = -dx / bx.width * zug.r.w; ty = -dy / bx.height * zug.r.h; }
    ziele().forEach(function (n) {
      var s = S[n], m = s.m[s.modus], teile = fest(s) || wahl === null ? [0, 1] : [wahl], fx = tx, fy = ty;
      teile.forEach(function (i) { var p = zug.p[n][i]; fx = Math.max(p.w / 2 - p.cx, Math.min(1 - p.w / 2 - p.cx, fx)); fy = Math.max(p.h / 2 - p.cy, Math.min(1 - p.h / 2 - p.cy, fy)); });
      teile.forEach(function (i) { m[i].cx = zug.p[n][i].cx + fx; m[i].cy = zug.p[n][i].cy + fy; });
    });
    mal();
  });
  function los(e) {
    if (!fing[e.pointerId]) return; delete fing[e.pointerId];
    if (Object.keys(fing).length || !zug) return;
    bu.classList.remove("zieht", "zoomt"); var z = zug; if (z.weit && z.alt !== stand()) { zurueck.push(z.alt); vor = []; } zug = null;
    if (z.weit) { tipp = 0; return alles(); }
    if (z.art === "daumen") { tipp = 0; return normal(); }
    tipp = Date.now(); tippOrt = [e.clientX, e.clientY];
    if (z.box !== null) { if (wahl !== z.box) { stell(z.box); alles(); } } else if (wahl !== null && sicht() === "ganz") { wahl = null; alles(); }
  }
  bu.addEventListener("pointerup", los); bu.addEventListener("pointercancel", los);
  $("zc").addEventListener("click", normal);

  var R = $("regler"), rz = null;
  function rset(e) { var b = R.getBoundingClientRect(), lo = tief(S[cur]); setzWert(lo * Math.pow(MAX / lo, Math.max(0, Math.min(1, (e.clientX - b.left) / b.width)))); mal(); }
  R.addEventListener("pointerdown", function (e) { R.setPointerCapture(e.pointerId); rz = stand(); rset(e); e.preventDefault(); });
  R.addEventListener("pointermove", function (e) { if (rz) rset(e); });
  R.addEventListener("pointerup", function () { if (rz) { if (rz !== stand()) { zurueck.push(rz); vor = []; } rz = null; alles(); } });
  R.addEventListener("dblclick", normal);
  R.addEventListener("keydown", function (e) { var d = e.key === "ArrowRight" ? 1.05 : e.key === "ArrowLeft" ? 1 / 1.05 : 0; if (d) { merken(); setzWert(wert(S[cur]) * d); alles(); } });

  // Position: ziehen spult, Start und Ende springen hin
  var bz = null;
  function spul(e) {
    var b = $("bahn").getBoundingClientRect(), t = Math.max(0, Math.min(1, (e.clientX - b.left) / b.width));
    if (ganzesVideo()) { var n = Math.round(t * (ende() - 1)), i = shotBei(n); sprung(n); if (i !== cur) { cur = i; alles(); } } else sprung(S[cur].a + Math.round(t * (anzahl() - 1)));
    malen();
  }
  $("bahn").addEventListener("pointerdown", function (e) { this.setPointerCapture(e.pointerId); bz = { lief: laeuft }; wahl = null; spiel(false); spul(e); alles(); e.preventDefault(); });
  $("bahn").addEventListener("pointermove", function (e) { if (bz) spul(e); });
  $("bahn").addEventListener("pointerup", function () { if (bz) { if (bz.lief) spiel(true); bz = null; alles(); } });
  $("ps").addEventListener("click", function () { waehle(0); }); $("pe").addEventListener("click", function () { waehle(1); });
  $("um").addEventListener("click", function () { merken(); S[cur].m.schwenk.reverse(); S[cur].eigen = true; wahl = null; alles(); });

  $("modi").addEventListener("click", function (e) { var b = e.target.closest("button"); if (!b || b.disabled || b.classList.contains("an")) return; merken(); setzModus(b.dataset.dcId.slice(6)); if (alle) toast(b.dataset.dcId === "modus-auto" ? "Autoframe für alle Shots" : "Manuell für alle Shots"); alles(); });
  $("next").addEventListener("click", function () { geh(alle ? 0 : Math.min(S.length - 1, cur + 1)); });
  $("prev").addEventListener("click", function () { if (alle) return; if (cur) geh(cur - 1); });
  $("undo").addEventListener("click", function () { laden(zurueck, vor); }); $("redo").addEventListener("click", function () { laden(vor, zurueck); });
  function weiterspielen() {
    if (wahl !== null) { wahl = null; sprung(S[cur].a); }
    else if (!laeuft && frame >= S[cur].b - 1) { if (schleife && !alle) sprung(S[cur].a); else if (cur === S.length - 1) { cur = 0; sprung(0); } }
    spiel(!laeuft); alles();
  }
  $("pause").addEventListener("click", weiterspielen);
  $("wechsel").addEventListener("click", function () { var n = sicht() === "ganz" ? "fertig" : "ganz"; if (fest(S[cur])) sichtF = n; else sichtB = n; alles(); });
  function export_() { toast("Hier geht es zum Export, siehe die festen Screens."); }
  $("export").addEventListener("click", export_); $("uebexport").addEventListener("click", function () { if (am) { am = ""; alles(); } else export_(); });

  // Übersicht
  $("zuruebersicht").addEventListener("click", function () { zeigUebersicht(true); });
  $("uebzurueck").addEventListener("click", function () { toast("Hier geht es zu deinen Videos."); });
  $("uebundo").addEventListener("click", function () { laden(zurueck, vor); });
  $("appwahl").addEventListener("click", function () { var m = $("appmenue"); m.hidden = !m.hidden; m.querySelectorAll("button").forEach(function (b) { b.classList.toggle("an", b.dataset.app === app); }); });
  $("appmenue").addEventListener("click", function (e) { var b = e.target.closest("button"); if (!b) return; app = b.dataset.app; this.hidden = true; alles(); });
  $("spanne").addEventListener("click", function () { film = !film; alles(); });
  // Verschieben: "alle" direkt in den Bildern (Inhalt geht mit dem Finger), "einzeln" am Rahmen unten (Rahmen geht mit)
  var am = "", az = null, af = {};
  function pult() {
    var ein = am === "einzeln", sh = S[cur], r = wirksam(sh.m[sh.modus][0], sh.f);
    $("pult").hidden = !am; $("uebaktionen").hidden = !!am; $("uebtext").hidden = !!am; $("uebkopf").classList.toggle("umsch", !!am); $("uebkopf").style.paddingLeft = am ? "10px" : "";
    $("uebkopf").innerHTML = am ? '<span><button data-um="alle" data-dc-id="um-alle"' + (ein ? "" : ' class="an"') + '>Alle</button><button data-um="einzeln" data-dc-id="um-einzeln"' + (ein ? ' class="an"' : "") + ">Einzeln</button></span>" : '<span id="uebtitel">' + S.length + '</span> Shots <small>in 9:16</small>';
    $("uebexport").firstChild.textContent = am ? "Fertig" : "Export"; $("uebzurueck").style.display = am ? "none" : ""; if (!am) return;
    $("pquelle").hidden = !ein; $("ptext").innerHTML = ein ? "Zieh den Rahmen, nur <b>Shot " + (cur + 1) + "</b> ändert sich. Tippe oben auf den nächsten." : "Zieh irgendwo in den Bildern, alle gehen mit. Mit zwei Fingern zoomst du. Einzeln geänderte bleiben.";
    $("pbild").src = $("k" + sh.v).src; setz($("prahmen"), r); $("ptag").textContent = "Shot " + (cur + 1);
    Array.prototype.forEach.call($("uebbogen").children, function (b, n) { b.classList.toggle("bleibt", !ein && S[n].eigen); b.classList.toggle("an", ein && n === cur); });
  }
  $("uebkopf").addEventListener("click", function (e) { var b = e.target.closest("[data-um]"); if (b) { am = b.dataset.um; alles(); } });
  function spanA() { var k = Object.keys(af), a = af[k[0]], b = af[k[1]]; return Math.hypot(a[0] - b[0], a[1] - b[1]); }
  function greifA(el, imBild) {
    el.addEventListener("pointerdown", function (e) {
      if (!am || imBild !== (am === "alle") && !(imBild && e.target.closest(".thumb"))) return; af[e.pointerId] = [e.clientX, e.clientY]; e.preventDefault(); alle = am === "alle";
      if (Object.keys(af).length === 2) { az.d = spanA(); az.f = {}; ziele().forEach(function (i) { az.f[i] = S[i].f; }); return; }
      var k = e.target.closest(".thumb"); az = { el: el, x: e.clientX, y: e.clientY, alt: null, weit: false, k: k, p: {} }; alle = false; az.alt = stand(); alle = am === "alle"; if (imBild && !alle) return;
      ziele().forEach(function (i) { var s = S[i]; if (!fest(s)) return; az.p[i] = wirksam(s.m[s.modus][0], s.f); });
    });
    el.addEventListener("pointermove", function (e) {
      if (!az || !af[e.pointerId]) return; af[e.pointerId] = [e.clientX, e.clientY]; var dx = e.clientX - az.x, dy = e.clientY - az.y;
      if (!az.weit) { if (Math.hypot(dx, dy) < 5) return; az.weit = true; try { el.setPointerCapture(e.pointerId); } catch (_) {} }
      Object.keys(az.p).forEach(function (i) {
        var s = S[i], p = az.p[i]; if (am === "einzeln") s.eigen = true; if (s.modus === "auto") { s.m.manuell = kopie(s.m.auto); s.modus = "manuell"; } var m = s.m.manuell;
        if (az.d && Object.keys(af).length === 2) { s.f = Math.min(MAX, Math.max(1, az.f[i] * spanA() / az.d)); return; }
        if (az.d) return;
        var b = imBild ? $("uebbogen").querySelector(".bild").getBoundingClientRect() : $("pbild").getBoundingClientRect(), tx = imBild ? -dx / b.width * p.w : dx / b.width, ty = imBild ? -dy / b.height * p.h : dy / b.height;
        m.forEach(function (P) { P.cx = Math.max(p.w / 2, Math.min(1 - p.w / 2, p.cx + tx)); P.cy = Math.max(p.h / 2, Math.min(1 - p.h / 2, p.cy + ty)); });
      });
      Array.prototype.forEach.call($("uebbogen").children, function (b, n) { kachelBild(b, n); }); pult();
    });
    function aus(e) {
      if (!af[e.pointerId]) return; delete af[e.pointerId]; if (Object.keys(af).length || !az) return; alle = false; var z = az; az = null;
      if (z.weit) { if (z.alt !== stand()) { zurueck.push(z.alt); vor = []; } alles(); }
      else if (z.k) { cur = Array.prototype.indexOf.call($("uebbogen").children, z.k); sprung(S[cur].a); alles(); }
    }
    el.addEventListener("pointerup", aus); el.addEventListener("pointercancel", aus);
  }
  greifA($("pquelle"), false); greifA($("uebbogen"), true);
  $("ueballe").addEventListener("click", function () { am = "alle"; alles(); });
  $("uebauto").addEventListener("click", function () { merken(); var a = alle; alle = true; setzModus("auto"); alle = a; alles(); toast("Autoframe für alle Shots. Rückgängig geht oben."); });
  $("uebvorn").addEventListener("click", function () { zeigUebersicht(false); geh(0); spiel(true); alles(); });

  // Mehr
  $("mehr").addEventListener("click", function () { if (alle) return toast("Wähle dafür einen einzelnen Shot."); spiel(false); alles(); $("toast").hidden = true; $("blatt").hidden = false; });
  $("schleife").addEventListener("click", function (e) { e.stopPropagation(); schleife = !schleife; alles(); });
  $("blatt").addEventListener("click", function (e) {
    var b = e.target.closest("[data-tu]"); if (!b && e.target !== $("blatt")) return; $("blatt").hidden = true; if (!b) return;
    if (b.dataset.tu === "schnitt") return schnitt();
    if (b.dataset.tu === "wie") { if (!cur) return toast("Das ist der erste Shot."); merken(); var alt = S[cur - 1], sh = S[cur]; sh.modus = alt.modus === "auto" ? "manuell" : alt.modus; sh.f = alt.f; sh.eigen = true; if (alt.modus === "schwenk") sh.m.schwenk = kopie(alt.m.schwenk); else sh.m.manuell = kopie(alt.m[alt.modus]); }
    else if (b.dataset.tu === "neu") { merken(); var s2 = S[cur]; S[cur] = frisch(s2.v, s2.a, s2.b); S[cur].modus = "auto"; S[cur].eigen = true; }
    else { merken(); S[cur] = frisch(S[cur].v, S[cur].a, S[cur].b); }
    wahl = null; alles();
  });

  // Schnitt korrigieren: teilen am Bild oder mit einem Nachbarn verbinden
  var sn = 0, holt = false, nochmal = false;
  function hol(n, c, fertig) {
    var ok = false, d = function () { if (ok) return; ok = true; v.removeEventListener("seeked", d); c.getContext("2d").drawImage(quelle(), 0, 0, c.width, c.height); fertig(); };
    if (!bereit) return d(); v.addEventListener("seeked", d); setTimeout(d, 500); v.currentTime = (n + .5) / FPS;
  }
  function zeigSchnitt() {
    var s = S[cur]; $("sg").style.left = $("sf").style.width = (sn - s.a - 1) / Math.max(1, s.b - s.a - 2) * 100 + "%"; $("sm").disabled = sn <= s.a + 1; $("sp").disabled = sn >= s.b - 1;
    if (holt) { nochmal = true; return; } holt = true;
    hol(sn - 1, $("sa"), function () { hol(sn, $("sb"), function () { holt = false; if (nochmal) { nochmal = false; zeigSchnitt(); } }); });
  }
  function schnitt() {
    spiel(false); alle = false; alles(); var s = S[cur]; sn = Math.max(s.a + 1, Math.min(s.b - 1, frame)); blatt = "schnitt";
    $("sl").textContent = "Shot " + (cur + 1) + " endet hier"; $("vn").disabled = cur === S.length - 1; $("vv").disabled = !cur; $("toast").hidden = true; $("schnittblatt").hidden = false; zeigSchnitt();
  }
  function zu(n) { $("schnittblatt").hidden = true; blatt = null; sprung(n); alles(); }
  function sset(e) { var b = $("sr").getBoundingClientRect(), s = S[cur]; sn = s.a + 1 + Math.round(Math.max(0, Math.min(1, (e.clientX - b.left) / b.width)) * (s.b - s.a - 2)); zeigSchnitt(); }
  var sz = false;
  $("schere").addEventListener("click", schnitt);
  $("sr").addEventListener("pointerdown", function (e) { this.setPointerCapture(e.pointerId); sz = true; sset(e); e.preventDefault(); });
  $("sr").addEventListener("pointermove", function (e) { if (sz) sset(e); }); $("sr").addEventListener("pointerup", function () { sz = false; });
  $("sm").addEventListener("click", function () { sn--; zeigSchnitt(); }); $("sp").addEventListener("click", function () { sn++; zeigSchnitt(); });
  $("sx").addEventListener("click", function () { zu(sn); }); $("schnittblatt").addEventListener("click", function (e) { if (e.target === this) zu(sn); });
  $("st").addEventListener("click", function () {
    merken(); var s = S[cur], neu = kopie(s), c = document.createElement("canvas"); c.width = 320; c.height = 180; c.getContext("2d").drawImage($("sb"), 0, 0, 320, 180); bilder[sn] = c;
    neu.a = sn; s.b = sn; S.splice(cur + 1, 0, neu); cur++; zu(sn); toast("Geteilt. Shot " + (cur + 1) + " beginnt hier.");
  });
  $("vn").addEventListener("click", function () { merken(); S[cur].b = S[cur + 1].b; S.splice(cur + 1, 1); zu(S[cur].a); toast("Mit dem nächsten Shot verbunden."); });
  $("vv").addEventListener("click", function () { merken(); S[cur - 1].b = S[cur].b; S.splice(cur, 1); cur--; zu(S[cur].a); toast("Mit dem vorherigen Shot verbunden."); });

  // Wiedergabe: Bild und Ausschnitt gehören immer zum selben Frame. Am Ende eines Shots geht es mit dem nächsten weiter, außer "Shot wiederholen" ist an.
  function takt(t) {
    if (!bereit || blatt) return; var n = Math.floor(t * FPS + .01), s = S[cur];
    if (warte !== null) { if (Math.abs(n - warte) > 2) return; warte = null; }
    if (n < s.b && n >= s.a) { frame = n; return malen(); }
    if (!laeuft) return;
    if (schleife && !alle) { sprung(s.a); v.play().catch(function () {}); }
    else if (Object.keys(fing).length || rz) { spiel(false); sprung(s.b - 1); }
    else if (n < ende()) { frame = n; cur = shotBei(n); wahl = null; alles(); }
    else halt();
  }
  function halt() { if (schleife && !alle) { sprung(S[cur].a); v.play().catch(function () {}); } else { spiel(false); sprung(S[cur].b - 1); alles(); } }
  function start() {
    bereit = true; sprung(S[cur].a);
    if (v.requestVideoFrameCallback) { var cb = function (_, m) { takt(m.mediaTime); v.requestVideoFrameCallback(cb); }; v.requestVideoFrameCallback(cb); }
    else (function raf() { takt(v.currentTime); requestAnimationFrame(raf); })();
    v.addEventListener("seeked", function () { if (!blatt) malen(); });
    alles();
  }
  v.addEventListener("ended", halt);
  // data:-Videos spielt Safari nicht ab, darum über eine Blob-Adresse
  if (/^data:/.test(v.src)) { try { var teile = v.src.split(","), roh = atob(teile[1]), arr = new Uint8Array(roh.length); for (var i = 0; i < roh.length; i++) arr[i] = roh.charCodeAt(i); v.src = URL.createObjectURL(new Blob([arr], { type: "video/mp4" })); } catch (e) {} }
  if (v.readyState >= 2) start(); else v.addEventListener("loadeddata", start, { once: true });
  v.load();
  // Ohne Video läuft die Zeit über Standbildern
  var t0 = null; (function ohne(t) { if (!bereit && laeuft && t) { if (t0 !== null && t - t0 > 1000 / FPS) { t0 = t; if (frame + 1 >= S[cur].b) { if (schleife && !alle) frame = S[cur].a; else if (cur < S.length - 1) { frame++; cur++; wahl = null; alles(); } else { laeuft = false; alles(); } } else frame++; malen(); } else if (t0 === null) t0 = t; } requestAnimationFrame(ohne); })();
  document.addEventListener("gesturestart", function (e) { e.preventDefault(); });
  if (window.ResizeObserver) new ResizeObserver(malen).observe(bu);
  Promise.all(Array.prototype.map.call(document.querySelectorAll("img[id^=k]"), function (i) { return i.decode ? i.decode().catch(function () {}) : 0; })).then(alles);
  alles();
})();
