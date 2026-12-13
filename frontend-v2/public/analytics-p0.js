/* Shared SPA/static attribution. No full URL, free query or account ID in telemetry. */
(function (w) {
  'use strict';
  var KEYS = ['utm_source', 'utm_medium', 'utm_campaign', 'utm_content'];
  var TTL = 30 * 86400000, SESSION_TTL = 30 * 60000;
  var FORMAT = /^[A-Za-z0-9][A-Za-z0-9_.-]{0,99}$/;
  var pending = {}, started = false, writes = [], unavailable = false, flights = {};
  function read(k) { try { return JSON.parse(w.localStorage.getItem(k) || 'null'); } catch (_) { unavailable = true; return null; } }
  function save(k, v) { try { w.localStorage.setItem(k, JSON.stringify(v)); return true; } catch (_) { unavailable = true; return false; } }
  function valid(input) {
    var out = {};
    KEYS.forEach(function (k) { if (typeof input[k] === 'string' && FORMAT.test(input[k])) out[k] = input[k]; });
    return out.utm_source ? out : {};
  }
  function consent() { return read('analytics_consent_v1') === true; }
  function touch() {
    if (!consent()) return {};
    var s = read('analytics_first_touch_v1');
    if (s && s.at <= Date.now() && Date.now() - s.at < TTL) return valid(s.values || {});
    if (pending.utm_source && save('analytics_first_touch_v1', { at: Date.now(), values: pending })) return pending;
    return {};
  }
  function session() {
    if (!consent()) return null;
    var s = read('analytics_session_v1');
    if (s && /^[a-f0-9]{32}$/.test(s.key) && s.at <= Date.now() && Date.now() - s.at < SESSION_TTL) return s;
    if (!w.crypto || !w.crypto.getRandomValues) return null;
    var bytes = new Uint8Array(16); w.crypto.getRandomValues(bytes);
    s = { key: Array.from(bytes, function (v) { return v.toString(16).padStart(2, '0'); }).join(''), at: Date.now(), sent: {} };
    return save('analytics_session_v1', s) ? s : null;
  }
  function metadata() {
    if (!consent()) return { attribution_status: unavailable ? 'storage_unavailable' : 'no_consent' };
    var values = touch(), s = session();
    if (!s || unavailable) return { attribution_status: 'storage_unavailable' };
    return Object.assign({}, values, { attribution_status: values.utm_source ? 'tagged' : 'unknown', analytics_session: s.key });
  }
  function goal(name) { if (consent()) try { if (typeof w.ym === 'function') w.ym(110093497, 'reachGoal', name); } catch (_) {} }
  function markSent(name, key) {
    var latest = read('analytics_session_v1');
    if (latest && latest.key === key) {
      latest.sent = latest.sent || {}; latest.sent[name] = true; save('analytics_session_v1', latest);
    }
  }
  function send(name) {
    var s = session(), meta = metadata();
    if (!s || s.sent[name] || flights[name]) return Promise.resolve();
    var payload = { event: name, session_key: s.key, storage_allowed: true };
    KEYS.forEach(function (k) { if (meta[k]) payload[k] = meta[k]; });
    var headers = { 'Content-Type': 'application/json' }, token;
    try { token = w.localStorage.getItem('access_token'); } catch (_) {}
    if (token) headers.Authorization = 'Bearer ' + token;
    var c = new AbortController(), timer = w.setTimeout(function () { c.abort(); }, 1500);
    flights[name] = true;
    var request = w.fetch('/api/analytics/traffic', { method: 'POST', headers: headers, body: JSON.stringify(payload), signal: c.signal, keepalive: true })
      .then(function (res) { return res.ok ? res.json() : null; }).then(function (result) {
        if (result && result.accepted) markSent(name, s.key);
      }).catch(function () {}).finally(function () { w.clearTimeout(timer); delete flights[name]; });
    writes.push(request); return request;
  }
  function prompt() {
    if (read('analytics_consent_v1') !== null || !w.document || w.document.getElementById('analytics-consent')) return;
    var box = w.document.createElement('div'); box.id = 'analytics-consent'; box.setAttribute('role', 'region'); box.setAttribute('aria-label', 'Аналитика');
    box.style.cssText = 'position:fixed;bottom:12px;left:12px;right:12px;max-width:620px;z-index:9999;padding:14px;border:1px solid #8886;border-radius:12px;background:var(--surface,#fff);color:var(--text,#222);box-shadow:0 4px 20px #0002;font:14px sans-serif';
    var text = w.document.createElement('span'); text.textContent = 'Разрешить сохранить источник перехода и случайный ключ на 30 минут для аналитики? Источник хранится до 30 дней. '; box.appendChild(text);
    [['Разрешить', true], ['Без аналитики', false]].forEach(function (item) {
      var b = w.document.createElement('button'); b.textContent = item[0]; b.style.margin = '6px';
      b.onclick = function () { setConsent(item[1]); box.remove(); }; box.appendChild(b);
    });
    (w.document.body || w.document.documentElement).appendChild(box);
  }
  function capture() {
    var params = new URLSearchParams(w.location.search), values = {};
    KEYS.forEach(function (k) { values[k] = params.get(k); }); pending = valid(values);
    if (pending.utm_source) {
      if (consent()) { touch(); send('campaign_landing'); }
      else if (w.document.readyState === 'loading') w.document.addEventListener('DOMContentLoaded', prompt, { once: true });
      else prompt();
    }
  }
  function startRegistration() {
    started = true; if (!consent()) { prompt(); return Promise.resolve(); }
    var s = session();
    if (s && !s.sent.started_goal) { goal('registration_started'); markSent('started_goal', s.key); }
    return send('registration_started');
  }
  function setConsent(allowed) {
    save('analytics_consent_v1', allowed === true);
    if (allowed) { if (pending.utm_source) { touch(); send('campaign_landing'); } if (started) startRegistration(); }
    else ['analytics_first_touch_v1', 'analytics_session_v1', 'utm_params'].forEach(function (k) { try { w.localStorage.removeItem(k); } catch (_) {} });
  }
  function registered() { var s = session(); if (!s || s.sent.registered_goal) return; goal('registered'); markSent('registered_goal', s.key); }
  w.CoachAnalytics = { capture: capture, metadata: metadata, startRegistration: startRegistration, registered: registered, setConsent: setConsent,
    flush: function () { return Promise.all(writes); } };
  // Production nginx serves a separate static RU/EN landing, not the Vue root.
  // Keep its existing validation/UI and wrap only its common auth entry points.
  function staticAuth() {
    if (typeof w.apiPost === 'function') {
      var post = w.apiPost;
      w.apiPost = async function (url, body) {
        if (url !== '/api/auth/register') return post(url, body);
        try { await startRegistration(); body = Object.assign({}, body, metadata()); } catch (_) {}
        var result = await post(url, body);
        try { registered(); } catch (_) {}
        return result;
      };
    }
    if (typeof w.showScreen === 'function') {
      var show = w.showScreen;
      w.showScreen = function (name) { var result = show(name); if (name === 'register') try { startRegistration(); } catch (_) {} return result; };
      var form = w.document.getElementById('screen-register');
      if (form && form.style.display !== 'none') try { startRegistration(); } catch (_) {}
    }
    if (typeof w.loginWithGoogle === 'function') {
      w.loginWithGoogle = function () {
        Promise.all(writes).catch(function () {}).finally(function () {
          var attrs; try { attrs = metadata(); } catch (_) { attrs = { attribution_status: 'unknown' }; }
          w.location.href = '/api/auth/google?' + new URLSearchParams(attrs).toString();
        });
      };
    }
  }
  if (w.document.readyState === 'loading') w.document.addEventListener('DOMContentLoaded', staticAuth, { once: true });
  else staticAuth();
  capture();
})(window);
