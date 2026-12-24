(function () {
  "use strict";
  var FPS = 24, A = 16 / 9, Z = 9 / 16, MAX = 3;
  var W = Math.min(1, Z / A), H = Math.min(1, A / Z);
  var IC = {"auto":"<svg class=\"i\" viewBox=\"0 0 24 24\" aria-hidden=\"true\"><path d=\"M3 8V5a2 2 0 0 1 2-2h3M16 3h3a2 2 0 0 1 2 2v3M21 16v3a2 2 0 0 1-2 2h-3M8 21H5a2 2 0 0 1-2-2v-3\"/><circle cx=\"12\" cy=\"9.5\" r=\"2.5\"/><path d=\"M7.5 17c.6-2.6 2.3-4 4.5-4s3.9 1.4 4.5 4\"/></svg>","manuell":"<svg class=\"i\" viewBox=\"0 0 24 24\" aria-hidden=\"true\"><path d=\"M12 3v18M3 12h18M12 3 9.5 5.5M12 3l2.5 2.5M12 21l-2.5-2.5M12 21l2.5-2.5M3 12l2.5-2.5M3 12l2.5 2.5M21 12l-2.5-2.5M21 12l-2.5 2.5\"/></svg>","beweg":"<svg class=\"i\" viewBox=\"0 0 24 24\" aria-hidden=\"true\"><rect x=\"2.5\" y=\"9\" width=\"5.5\" height=\"9.5\" rx=\"1.2\"/><rect x=\"13.5\" y=\"3.5\" width=\"8\" height=\"15\" rx=\"1.5\" stroke-dasharray=\"2.6 2.6\"/><path d=\"M10 14h7M14.7 11.5l2.5 2.5-2.5 2.5\"/></svg>","pause":"<svg class=\"i\" viewBox=\"0 0 24 24\" aria-hidden=\"true\"><path d=\"M8.5 5.5v13M15.5 5.5v13\" stroke-width=\"3\"/></svg>","play":"<svg class=\"i\" viewBox=\"0 0 24 24\" aria-hidden=\"true\"><path d=\"M8 5.5v13l10.5-6.5z\" fill=\"currentColor\"/></svg>","rand":"<svg class=\"i\" viewBox=\"0 0 24 24\" aria-hidden=\"true\"><path d=\"M20 4v16M4 12h11M11 8l4 4-4 4\"/></svg>","pixel":"<svg class=\"i\" viewBox=\"0 0 24 24\" aria-hidden=\"true\"><rect x=\"4\" y=\"4\" width=\"16\" height=\"16\" rx=\"1\"/><path d=\"M4 12h16M12 4v16\"/></svg>","weit":"<svg class=\"i\" viewBox=\"0 0 24 24\" aria-hidden=\"true\"><rect x=\"3\" y=\"4.5\" width=\"18\" height=\"15\" rx=\"2\"/></svg>","ganz":"<svg class=\"i\" viewBox=\"0 0 24 24\" aria-hidden=\"true\"><rect x=\"2.5\" y=\"5.5\" width=\"19\" height=\"13\" rx=\"1.8\"/><path d=\"M8.8 5.5v13M15.2 5.5v13\"/></svg>","hoch":"<svg class=\"i\" viewBox=\"0 0 24 24\" aria-hidden=\"true\"><rect x=\"7\" y=\"3\" width=\"10\" height=\"18\" rx=\"1.8\"/></svg>"};
  var HAKEN = "<svg class=\"stift\" viewBox=\"0 0 26 26\" role=\"img\" aria-label=\"geprüft\"><path class=\"h\" d=\"M5 13.5c2 1.7 3.5 3.6 4.6 6C12.3 13.5 16 8 21.5 3.8\"/><path class=\"v\" d=\"M5 13.5c2 1.7 3.5 3.6 4.6 6C12.3 13.5 16 8 21.5 3.8\"/></svg>", FRAGE = "<svg class=\"stift\" viewBox=\"0 0 26 26\" role=\"img\" aria-label=\"bitte prüfen\"><path class=\"h\" d=\"M7.200 8.200C7.600 4.600 10.200 3 13 3.200c3.200.2 5 2.200 4.800 4.700-.2 3.300-4.900 3.700-5 7.600M12.600 21.300l.2.300\"/><path class=\"v\" d=\"M7.200 8.200C7.600 4.600 10.200 3 13 3.200c3.200.2 5 2.200 4.800 4.700-.2 3.300-4.900 3.700-5 7.600M12.600 21.300l.2.300\"/></svg>";
  var B = [[0, 76], [76, 172], [172, 234], [234, 284], [284, 356], [356, 423], [423, 519], [519, 591], [591, 663]];
  // Vorschläge: Autoframe [x, y, Größe], Bewegung [Start, Ende], Hinweis ("?" prüfen, "b" Bewegung möglich)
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
  var pt = function (p) { return { cx: p[0], cy: p[1], s: p[2] }; };
  function frisch(i) { var v = V[i]; return { modus: "auto", f: 1, ok: false, m: { auto: [pt(v[0]), pt(v[0])], manuell: [pt(v[0]), pt(v[0])], schwenk: v[1].map(pt) } }; }
  var S = V.map(function (_, i) { return frisch(i); });
  // wahl: null = ganze Bewegung, 0 = Start, 1 = Ende
  var cur = 0, wahl = null, sicht = "fertig", laeuft = true, frame = 0, zurueck = [], vor = [], farbe = "#fff";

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
  function anzahl() { return B[cur][1] - B[cur][0]; }
  function kNow() { return Math.max(0, Math.min(anzahl() - 1, frame - B[cur][0])); }
  function begrenzt(sh) {
    if (fest(sh)) return false;
    return sh.m[sh.modus].some(function (P) { var e = wirksam(P, sh.f); return P.s / sh.f > 1.0005 || Math.abs(e.cx - P.cx) > .002 || Math.abs(e.cy - P.cy) > .002; });
  }
  function fmin(sh) { var m = sh.m[sh.modus]; return Math.min(m[0].s, m[1].s); }

  // Der Regler wirkt auf die ganze Bewegung oder, wenn gewählt, nur auf Start oder Ende.
  function wert(sh) { return wahl === null ? sh.f : sh.f / sh.m[sh.modus][wahl].s; }
  function tief(sh) { return wahl === null ? fmin(sh) : 1; }
  function setzWert(z) {
    var sh = S[cur]; z = Math.min(MAX, Math.max(tief(sh), z)); if (Math.abs(z - 1) < .035) z = 1;
    if (wahl === null) sh.f = z; else sh.m[sh.modus][wahl].s = sh.f / z;
  }
  function normal() {
    var sh = S[cur], alt = JSON.stringify([S, cur]);
    if (wahl === null) sh.f = 1; else sh.m[sh.modus][wahl].s = V[cur][1][wahl][2];
    if (JSON.stringify([S, cur]) !== alt) { zurueck.push(alt); vor = []; toast("Zoom zurückgesetzt"); } alles();
  }

  function merken() { zurueck.push(JSON.stringify([S, cur])); if (zurueck.length > 100) zurueck.shift(); vor = []; }
  function laden(von, nach) { if (!von.length) return; nach.push(JSON.stringify([S, cur])); var x = JSON.parse(von.pop()); S = x[0]; if (x[1] !== cur) geh(x[1]); if (fest(S[cur])) wahl = null; alles(); }

  var cv = $("cv"), cx = cv.getContext("2d"), mc = $("mc"), mx = mc.getContext("2d"), v = $("v"), q = $("quelle"), bu = $("buehne"), bereit = false;
  function quelle() { return bereit ? v : $("k" + cur); }
  function setz(el, r) { el.style.left = (r.cx - r.w / 2) * 100 + "%"; el.style.top = (r.cy - r.h / 2) * 100 + "%"; el.style.width = r.w * 100 + "%"; el.style.height = r.h * 100 + "%"; }
  function strich(r, b, d) { mx.setLineDash(d || []); mx.lineWidth = b; mx.strokeStyle = farbe; mx.strokeRect((r.cx - r.w / 2) * mc.width + b / 2, (r.cy - r.h / 2) * mc.height + b / 2, r.w * mc.width - b, r.h * mc.height - b); }

  function malen() {
    var sh = S[cur], n = anzahl(), k = kNow(), r = ausschnitt(sh, k, n), src = quelle(), dpr = 2, ganz = sicht === "ganz";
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
    $("bi").style.width = (k / (n - 1)) * 100 + "%";
    if (ganz) setz($("jetzt"), r);
  }

  function rahmen() {
    var sh = S[cur], f = fest(sh), a = wirksam(sh.m[sh.modus][0], sh.f), b = wirksam(sh.m[sh.modus][1], sh.f), g = sicht === "ganz";
    [["ra", g], ["rb", g && !f], ["jetzt", g && !f], ["ta", !f], ["rf", !g], ["tf", wahl !== null]].forEach(function (x) { $(x[0]).hidden = !x[1]; });
    $("tf").textContent = wahl === 0 ? "Start" : "Ende";
    $("linie").style.display = g && !f ? "" : "none"; $("maske").parentNode.style.display = g ? "" : "none";
    if (!g) return;
    setz($("ra"), a); setz($("rb"), b);
    $("maske").setAttribute("d", loecher(f ? [a] : [a, b]));
    var d = "M" + a.cx * 1600 + " " + a.cy * 900 + "L" + b.cx * 1600 + " " + b.cy * 900; $("l1").setAttribute("d", d); $("l2").setAttribute("d", d);
    $("c1").setAttribute("cx", a.cx * 1600); $("c1").setAttribute("cy", a.cy * 900); $("c2").setAttribute("cx", b.cx * 1600); $("c2").setAttribute("cy", b.cy * 900);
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
    var t = z.toFixed(1).replace(".", ",") + "×"; $("zw").textContent = t; $("regler").setAttribute("aria-valuetext", t);
    $("eng").style.width = (fest(sh) || wahl !== null ? 0 : p(Math.max(sh.m.schwenk[0].s, sh.m.schwenk[1].s))) + "%";
    $("wer").innerHTML = wahl === null ? IC.weit : '<span class="wer">' + (wahl ? "Ende" : "Start") + "</span>";
  }

  // Nur Warnungen, sonst nichts über dem Bild
  function meldung() {
    var sh = S[cur], px = Math.round(1214 * wirksam(sh.m[sh.modus][wahl === null ? 1 : wahl], sh.f).s / 2) * 2, h = "";
    if (begrenzt(sh)) h = IC.rand + "<span>Am Bildrand gekürzt</span>";
    else if (px < 1080 && wert(sh) > 1.05 && (fest(sh) || wahl !== null)) h = IC.pixel + "<span>Wird weicher: " + px + " statt 1080 Pixel breit</span>";
    else if (V[cur][2] === "?" && sh.modus === "auto" && !sh.ok) h = FRAGE + "<span>" + V[cur][3] + "</span>";
    $("meldung").innerHTML = h; $("meldung").hidden = !h;
  }

  function bogen() {
    var L = $("leiste");
    if (!L.children.length) V.forEach(function (_, i) {
      var b = document.createElement("button"); b.className = "thumb"; b.setAttribute("aria-label", "Shot " + (i + 1)); b.setAttribute("data-dc-id", "shot-" + (i + 1));
      b.innerHTML = '<span class="bild"><canvas width="84" height="150"></canvas><span class="m"></span></span><span class="nr"><b>' + (i + 1) + "</b></span>";
      b.addEventListener("click", function () { geh(i); alles(); }); L.appendChild(b);
    });
    S.forEach(function (sh, i) {
      var b = L.children[i], g = b.querySelector("canvas").getContext("2d"), r = wirksam(sh.m[sh.modus][1], sh.f), im = $("k" + i);
      b.classList.toggle("an", i === cur); b.querySelector(".m").innerHTML = IC[sh.modus === "schwenk" ? "beweg" : sh.modus];
      if (im.naturalWidth) g.drawImage(im, (r.cx - r.w / 2) * 320, (r.cy - r.h / 2) * 180, r.w * 320, r.h * 180, 0, 0, 84, 150);
      var alt = b.querySelector(".stift"); if (alt) alt.remove();
      var z = sh.ok ? HAKEN : V[i][2] === "?" ? FRAGE : ""; if (z) b.querySelector(".bild").insertAdjacentHTML("beforeend", z);
    });
    var c = L.children[cur]; L.scrollLeft = c.offsetLeft - L.offsetLeft - 60;
  }

  function alles() {
    var sh = S[cur], g = sicht === "ganz", b = !fest(sh);
    farbe = getComputedStyle(document.documentElement).getPropertyValue("--accent").trim() || farbe;
    $("nr").textContent = $("nr2").textContent = cur + 1;
    $("zeit").textContent = (anzahl() / FPS).toFixed(1).replace(".", ",") + " s"; $("zeit").hidden = b;
    $("ps").hidden = $("pe").hidden = $("um").hidden = !b; $("ps").className = wahl === 0 ? "an" : ""; $("pe").className = wahl === 1 ? "an" : "";
    q.className = g ? "quelle" : "ziel"; q.style.width = g ? "min(100cqw,177.78cqh)" : ""; q.style.aspectRatio = g ? "16/9" : "";
    $("mini").hidden = g; $("wechsel").setAttribute("data-dc-id", g ? "ansicht-fertig" : "ansicht-ganz"); $("wechsel").setAttribute("aria-label", g ? "Fertiges Bild zeigen" : "Ganzes Bild zeigen"); $("wechsel").innerHTML = g ? IC.hoch : IC.ganz;
    Array.prototype.forEach.call($("modi").children, function (el) {
      var m = el.dataset.dcId.slice(6), an = m === sh.modus; el.className = an ? "an" : ""; el.setAttribute("aria-pressed", an);
      var p = el.querySelector(".punkt"); if (p) p.remove(); if (m === "schwenk" && V[cur][2] === "b" && !an) el.insertAdjacentHTML("beforeend", '<span class="punkt" title="Bewegung möglich"></span>');
    });
    $("undo").disabled = !zurueck.length; $("redo").disabled = !vor.length; $("prev").disabled = cur === 0;
    $("export").className = "pille" + (S.every(function (s) { return s.ok; }) ? " primary" : "");
    $("pause").innerHTML = laeuft ? IC.pause : IC.play; $("pause").setAttribute("aria-label", laeuft ? "Pause" : "Abspielen");
    bogen(); rahmen(); regler(); meldung(); malen();
  }

  function sprung(n) { frame = n; if (bereit) v.currentTime = (n + .5) / FPS; }
  function spiel(an) { laeuft = an; if (bereit) { if (an) v.play().catch(function () {}); else v.pause(); } }
  function geh(i) { cur = i; wahl = null; sprung(B[i][0]); spiel(true); }
  function waehle(i) {
    if (wahl === i) { wahl = null; sprung(B[cur][0]); spiel(true); }
    else { wahl = i; spiel(false); sprung(i ? B[cur][1] - 1 : B[cur][0]); }
    alles();
  }
  function toast(t) { var e = $("toast"); e.textContent = t; e.hidden = false; clearTimeout(toast.t); toast.t = setTimeout(function () { e.hidden = true; }, 2400); }

  // Ziehen, Zwei-Finger-Zoom, Doppeltipp: gleich in beiden Ansichten
  var fing = {}, zug = null, tipp = 0;
  function abstand() { var k = Object.keys(fing), a = fing[k[0]], b = fing[k[1]]; return Math.hypot(a[0] - b[0], a[1] - b[1]); }
  function mal() { rahmen(); regler(); meldung(); malen(); }
  bu.addEventListener("pointerdown", function (e) {
    if (e.target.closest("button,.lauf")) return;
    bu.setPointerCapture(e.pointerId); fing[e.pointerId] = [e.clientX, e.clientY]; e.preventDefault();
    if (Object.keys(fing).length === 2) { zug = { art: "zoom", d: abstand(), f: wert(S[cur]), alt: zug && zug.alt || JSON.stringify([S, cur]), weit: true }; bu.classList.add("zieht"); return; }
    zug = { art: "zieh", x: e.clientX, y: e.clientY, alt: JSON.stringify([S, cur]), weit: false };
  });
  bu.addEventListener("pointermove", function (e) {
    if (!fing[e.pointerId] || !zug) return; fing[e.pointerId] = [e.clientX, e.clientY];
    var sh = S[cur];
    if (zug.art === "zoom") { if (Object.keys(fing).length === 2) { setzWert(zug.f * abstand() / zug.d); mal(); } return; }
    var dx = e.clientX - zug.x, dy = e.clientY - zug.y;
    if (!zug.weit) {
      if (Math.hypot(dx, dy) < 5) return; zug.weit = true; bu.classList.add("zieht");
      if (sh.modus === "auto") { sh.m.manuell = JSON.parse(JSON.stringify(sh.m.auto)); sh.modus = "manuell"; alles(); }
      zug.p = sh.m[sh.modus].map(function (P) { return wirksam(P, sh.f); }); zug.r = ausschnitt(sh, kNow(), anzahl());
    }
    var bx = q.getBoundingClientRect(), fx, fy;
    if (sicht === "ganz") { fx = dx / bx.width; fy = dy / bx.height; } else { fx = -dx / bx.width * zug.r.w; fy = -dy / bx.height * zug.r.h; }
    var m = sh.m[sh.modus], ziel = fest(sh) || wahl === null ? [0, 1] : [wahl];
    ziel.forEach(function (i) { var p = zug.p[i]; fx = Math.max(p.w / 2 - p.cx, Math.min(1 - p.w / 2 - p.cx, fx)); fy = Math.max(p.h / 2 - p.cy, Math.min(1 - p.h / 2 - p.cy, fy)); });
    ziel.forEach(function (i) { m[i].cx = zug.p[i].cx + fx; m[i].cy = zug.p[i].cy + fy; });
    mal();
  });
  function los(e) {
    if (!fing[e.pointerId]) return; delete fing[e.pointerId];
    if (Object.keys(fing).length || !zug) return;
    bu.classList.remove("zieht"); var weit = zug.weit; if (weit) { zurueck.push(zug.alt); vor = []; } zug = null;
    if (weit) { tipp = 0; return alles(); }
    var t = Date.now();
    if (t - tipp < 320) { tipp = 0; return normal(); }
    tipp = t;
    if (!fest(S[cur]) && sicht === "ganz") { var el = document.elementsFromPoint(e.clientX, e.clientY); if (el.indexOf($("tb")) >= 0) waehle(1); else if (el.indexOf($("ta")) >= 0) waehle(0); }
  }
  bu.addEventListener("pointerup", los); bu.addEventListener("pointercancel", los);

  var R = $("regler"), rz = null;
  function rset(e) { var b = R.getBoundingClientRect(), lo = tief(S[cur]); setzWert(lo * Math.pow(MAX / lo, Math.max(0, Math.min(1, (e.clientX - b.left) / b.width)))); mal(); }
  R.addEventListener("pointerdown", function (e) { R.setPointerCapture(e.pointerId); rz = JSON.stringify([S, cur]); rset(e); e.preventDefault(); });
  R.addEventListener("pointermove", function (e) { if (rz) rset(e); });
  R.addEventListener("pointerup", function () { if (rz) { if (rz !== JSON.stringify([S, cur])) { zurueck.push(rz); vor = []; } rz = null; alles(); } });
  R.addEventListener("dblclick", normal);
  R.addEventListener("keydown", function (e) { var d = e.key === "ArrowRight" ? 1.05 : e.key === "ArrowLeft" ? 1 / 1.05 : 0; if (d) { merken(); setzWert(wert(S[cur]) * d); alles(); } });

  // Position: ziehen spult, Start und Ende springen hin
  var bz = null;
  function spul(e) { var b = $("bahn").getBoundingClientRect(); sprung(B[cur][0] + Math.round(Math.max(0, Math.min(1, (e.clientX - b.left) / b.width)) * (anzahl() - 1))); malen(); }
  $("bahn").addEventListener("pointerdown", function (e) { this.setPointerCapture(e.pointerId); bz = { lief: laeuft || wahl !== null }; wahl = null; spiel(false); spul(e); alles(); e.preventDefault(); });
  $("bahn").addEventListener("pointermove", function (e) { if (bz) spul(e); });
  $("bahn").addEventListener("pointerup", function () { if (bz) { if (bz.lief) spiel(true); bz = null; alles(); } });
  $("ps").addEventListener("click", function () { waehle(0); }); $("pe").addEventListener("click", function () { waehle(1); });
  $("um").addEventListener("click", function () { merken(); S[cur].m.schwenk.reverse(); wahl = null; sprung(B[cur][0]); spiel(true); alles(); });

  $("modi").addEventListener("click", function (e) { var b = e.target.closest("button"); if (!b) return; var m = b.dataset.dcId.slice(6); if (m === S[cur].modus) return; merken(); S[cur].modus = m; S[cur].f = Math.max(S[cur].f, fmin(S[cur])); wahl = null; sprung(B[cur][0]); spiel(true); alles(); });
  $("next").addEventListener("click", function () {
    if (!S[cur].ok) { merken(); S[cur].ok = true; }
    if (cur < V.length - 1) geh(cur + 1); else toast(S.every(function (s) { return s.ok; }) ? "Alle Shots geprüft. Jetzt kannst du exportieren." : "Das war der letzte Shot."); alles();
  });
  $("prev").addEventListener("click", function () { if (cur) { geh(cur - 1); alles(); } });
  $("undo").addEventListener("click", function () { laden(zurueck, vor); }); $("redo").addEventListener("click", function () { laden(vor, zurueck); });
  $("pause").addEventListener("click", function () { if (wahl !== null) { wahl = null; sprung(B[cur][0]); } spiel(!laeuft); alles(); });
  $("wechsel").addEventListener("click", function () { sicht = sicht === "ganz" ? "fertig" : "ganz"; alles(); });
  $("export").addEventListener("click", function () { toast("Hier geht es zum Export, siehe die festen Screens."); });
  $("mehr").addEventListener("click", function () { $("blatt").hidden = false; });
  $("blatt").addEventListener("click", function (e) {
    var b = e.target.closest("[data-tu]"); if (!b && e.target !== $("blatt")) return; $("blatt").hidden = true; if (!b) return;
    if (b.dataset.tu === "wie") { if (!cur) return toast("Das ist der erste Shot."); merken(); S[cur] = JSON.parse(JSON.stringify(S[cur - 1])); S[cur].ok = false; if (S[cur].modus === "auto") { S[cur].modus = "manuell"; S[cur].m.manuell = JSON.parse(JSON.stringify(S[cur].m.auto)); S[cur].m.auto = frisch(cur).m.auto; } }
    else { merken(); S[cur] = frisch(cur); }
    wahl = null; spiel(true); alles();
  });

  // Wiedergabe: Bild und Ausschnitt gehören immer zum selben Frame
  function takt(t) {
    if (!bereit) return; frame = Math.floor(t * FPS + .01);
    if (frame >= B[cur][1] || frame < B[cur][0]) { sprung(B[cur][0]); if (laeuft) v.play().catch(function () {}); } else malen();
  }
  function start() {
    bereit = true; sprung(B[cur][0]); v.play().catch(function () { laeuft = false; alles(); });
    if (v.requestVideoFrameCallback) { var cb = function (_, m) { takt(m.mediaTime); v.requestVideoFrameCallback(cb); }; v.requestVideoFrameCallback(cb); }
    else (function raf() { takt(v.currentTime); requestAnimationFrame(raf); })();
    alles();
  }
  v.addEventListener("ended", function () { sprung(B[cur][0]); if (laeuft) v.play().catch(function () {}); });
  // data:-Videos spielt Safari nicht ab, darum über eine Blob-Adresse
  if (/^data:/.test(v.src)) { try { var teile = v.src.split(","), roh = atob(teile[1]), arr = new Uint8Array(roh.length); for (var i = 0; i < roh.length; i++) arr[i] = roh.charCodeAt(i); v.src = URL.createObjectURL(new Blob([arr], { type: "video/mp4" })); } catch (e) {} }
  if (v.readyState >= 2) start(); else v.addEventListener("loadeddata", start, { once: true });
  v.load();
  // Ohne Video läuft die Bewegung über einem Standbild
  var t0 = null; (function ohne(t) { if (!bereit) { if (laeuft && t) { if (t0 === null) t0 = t; frame = B[cur][0] + Math.floor((t - t0) / 1000 * FPS) % anzahl(); malen(); } } requestAnimationFrame(ohne); })();
  document.addEventListener("gesturestart", function (e) { e.preventDefault(); });
  if (window.ResizeObserver) new ResizeObserver(malen).observe(bu);
  Promise.all(Array.prototype.map.call(document.querySelectorAll("img[id^=k]"), function (i) { return i.decode ? i.decode().catch(function () {}) : 0; })).then(alles);
  alles();
})();
