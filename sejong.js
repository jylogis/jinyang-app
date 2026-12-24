// 세종센터 배차 이미지 읽기 — 배차 탭에서 "세종센터 · 이미지"를 골랐을 때만 불러와요. (이 파일이 고장 나도 앱의 다른 기능은 그대로)
// 이미지는 이 기기 안에서만 읽고 밖으로 보내지 않아요 (Tesseract, vendor/ocr).
(function () {
  function num(t) { // '4.8' '13.0' / 점을 못 읽은 '77' → 7.7 (CBM은 늘 소수 한 자리)
    t = String(t || '').replace(/,/g, '.').replace(/\s/g, '');
    if (/^\d{1,3}\.\d{1,2}$/.test(t)) return parseFloat(t);
    if (/^\d{2,4}$/.test(t)) return parseInt(t, 10) / 10;
    return null;
  }
  function time(t) { var m = /^(\d{1,2})[:;.]?(\d{2})$/.exec(String(t || '').replace(/\s/g, '')); return m && +m[1] < 24 && +m[2] < 60 ? ('0' + m[1]).slice(-2) + ':' + m[2] : ''; }
  function dock(t) { var m = /(\d{2})\s*[-–]\s*(\d{1,2})$/.exec(String(t || '').trim()); return m ? '출' + m[1] + '-' + m[2] : ''; }
  function driver(t) { var m = /([가-힣]{2,5})/.exec(String(t || '').replace(/\s/g, '').split('(')[0]); return m ? m[1] : ''; }
  // 한 줄의 낱말을 칸으로 묶기: 사이가 글자 높이보다 넓으면 다른 칸
  function cells(line) {
    // (라우터명 끝 번호 '010' 이 따로 떨어지면 시간·CBM으로 잘못 읽지 않게 뺌)
    var ws = line.words.filter(function (w) { return w.text.trim() && !/^[|_~>=\-–—.]+$/.test(w.text.trim()); }).sort(function (a, b) { return a.bbox.x0 - b.bbox.x0; });
    var h = ws.map(function (w) { return w.bbox.y1 - w.bbox.y0; }).sort(function (a, b) { return a - b; }), mh = h[h.length >> 1] || 20, out = [];
    ws.forEach(function (w) {
      var l = out[out.length - 1];
      if (l && w.bbox.x0 - l.x1 < mh * 1.1) { l.text += ' ' + w.text.trim(); l.x1 = w.bbox.x1; } else out.push({ text: w.text.trim(), x0: w.bbox.x0, x1: w.bbox.x1 });
    });
    return out.filter(function (c, i) { return i === 0 || !/^0\d{2}$/.test(c.text); });
  }
  function parse(lines) {
    var runs = [], cur = null, total = null, warn = [];
    lines.forEach(function (ln) {
      var cs = cells(ln), all = cs.map(function (c) { return c.text; }).join(' '), flat = all.replace(/\s/g, '');
      if (!cs.length || /매장명|점착시간|라우터명/.test(flat)) return;
      var nums = function (a) { return a.map(function (c) { return num(c.text); }).filter(function (n) { return n != null; }); };
      if (/총합|합계/.test(flat)) { var t = nums(cs); if (t.length) total = t[0]; cur = null; return; }
      if (/요약/.test(flat)) { var s = nums(cs); if (cur && s.length) cur.sum = s[0]; cur = null; return; }
      var ti = cs.findIndex(function (c, i) { return i > 0 || cs.length > 2 ? !!time(c.text) && !/\.\d$/.test(c.text) : false; });
      var before, after, tm = '';
      if (ti >= 0) { before = cs.slice(0, ti); after = cs.slice(ti + 1); tm = time(cs[ti].text); }
      else { var di = cs.findIndex(function (c) { return dock(c.text); }); if (di < 1) return; before = cs.slice(0, di); after = cs.slice(di); }
      var ri = before.findIndex(function (c) { return /톤|수도권|지입/.test(c.text); }), router = ri >= 0 ? before[ri].text : '';
      var rest = before.filter(function (c, i) { return i !== ri; });
      // 기사명과 매장명이 한 칸으로 붙었으면 괄호 뒤에서 나누기
      if (rest.length === 1 && /\(.*?\)+\s*[가-힣]/.test(rest[0].text)) { var m = /^(.*?\(.*?\)+)\s*(.+)$/.exec(rest[0].text); rest = [{ text: m[1] }, { text: m[2] }]; }
      var store = rest.length ? rest[rest.length - 1].text.replace(/\s/g, '') : '', drv = rest.length > 1 ? driver(rest[rest.length - 2].text) : '';
      if (router || !cur) {
        var rf = router.replace(/\s/g, ''), sm = /^.{0,2}?([야주])/.exec(rf), tn = /(\d(?:\.\d)?)톤/.exec(rf);
        cur = { cha: '', shift: sm ? (sm[1] === '야' ? '야간' : '주간') : (tm && +tm.slice(0, 2) >= 12 ? '야간' : '주간'), ton: tn ? tn[1] : '', driver: '', load_note: '', stores: [], sum: null };
        if (!sm) warn.push((store || '배차') + ' — 주간/야간을 읽지 못해 시간으로 정했어요');
        runs.push(cur);
      }
      if (drv && !cur.driver) cur.driver = drv;
      var dk = after.map(function (c) { return dock(c.text); }).filter(Boolean)[0] || '';
      var ns = nums(after.filter(function (c) { return !dock(c.text); }));
      cur.stores.push({ store: store, time: tm, dock: dk, cbm: ns.length ? ns[0] : 0, split: ns.length > 1 ? ns[1] : null, kind: '' });
    });
    return { runs: runs, total: total, warn: warn };
  }
  function load(src) { return new Promise(function (res, rej) { var s = document.createElement('script'); s.src = src; s.onload = res; s.onerror = function () { rej(new Error('글자 읽기 도구를 불러오지 못했어요')); }; document.head.appendChild(s); }); }
  async function toCanvas(file) { // 작은 이미지는 키우고, 초록 글씨도 또렷하게 흑백으로
    var url = URL.createObjectURL(file), im = new Image();
    try { await new Promise(function (res, rej) { im.onload = res; im.onerror = function () { rej(new Error('이미지를 열지 못했어요')); }; im.src = url; }); } finally { setTimeout(function () { URL.revokeObjectURL(url); }, 1000); }
    var k = Math.min(3, Math.max(1, 2000 / im.naturalWidth)); if (im.naturalWidth > 3200) k = 3200 / im.naturalWidth;
    var c = document.createElement('canvas'); c.width = Math.round(im.naturalWidth * k); c.height = Math.round(im.naturalHeight * k);
    var x = c.getContext('2d'); x.fillStyle = '#fff'; x.fillRect(0, 0, c.width, c.height); x.imageSmoothingQuality = 'high'; x.drawImage(im, 0, 0, c.width, c.height);
    return c;
  }
  async function read(files, onStep) {
    var base = new URL('vendor/ocr/', location.href).href;
    if (!window.Tesseract) { onStep('글자 읽기 도구 준비 중… (처음 한 번은 조금 걸려요)'); await load(base + 'tesseract.min.js'); }
    var w = await window.Tesseract.createWorker('kor', 1, { workerPath: base + 'worker.min.js', corePath: base, langPath: base, gzip: true, workerBlobURL: false });
    try {
      await w.setParameters({ tessedit_pageseg_mode: '6', preserve_interword_spaces: '1' });
      var out = { runs: [], warn: [] };
      for (var i = 0; i < files.length; i++) {
        onStep('이미지 읽는 중… ' + (i + 1) + ' / ' + files.length);
        var r = await w.recognize(await toCanvas(files[i]), {}, { text: true, blocks: true }), lines = [];
        (r.data.blocks || []).forEach(function (b) { b.paragraphs.forEach(function (p) { p.lines.forEach(function (l) { lines.push(l); }); }); });
        lines.sort(function (a, b) { return a.bbox.y0 - b.bbox.y0; });
        var p = parse(lines), got = p.runs.reduce(function (a, rn) { return a + (rn.sum != null ? rn.sum : rn.stores.reduce(function (x, s) { return x + s.cbm; }, 0)); }, 0);
        if (p.total != null && Math.abs(p.total - got) > 0.25) p.warn.push('이미지의 총합계는 ' + p.total + '인데 읽은 배차 합은 ' + (Math.round(got * 10) / 10) + '이에요. 빠진 줄이 있는지 이미지와 비교해 주세요');
        out.runs = out.runs.concat(p.runs); out.warn = out.warn.concat(p.warn);
      }
      return out;
    } finally { w.terminate(); }
  }
  window.JYSejong = { read: read, parse: parse };
})();
