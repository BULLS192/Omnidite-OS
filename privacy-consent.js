/* Omnidite portfolio privacy control v1 — local, dependency-free, per-origin. */
(() => {
  'use strict';
  const script = document.currentScript;
  if (!script || window.OmniditePrivacy || location.protocol === 'file:') return;
  const config = script.dataset;
  const hasAnalytics = Boolean(config.analytics);
  const KEY = 'omnidite:privacy-consent:v1';
  const signals = () => navigator.globalPrivacyControl === true || navigator.doNotTrack === '1';
  let choice = null;
  let persisted = true;
  let open = false;
  let settings = false;
  let focusReturn = null;
  let analyticsInput = null;
  let mount, launcher;
  const started = new WeakSet();
  function read() {
    try {
      const raw = JSON.parse(localStorage.getItem(KEY) || 'null');
      if (raw && raw.version === 1 && typeof raw.analytics === 'boolean' &&
          raw.analyticsConfigured === hasAnalytics) return raw;
    } catch { persisted = false; }
    return null;
  }
  choice = read();
  const allowed = category => category === 'essential' ||
    (category === 'analytics' && hasAnalytics && !signals() && choice?.analytics === true);
  window.OmniditePrivacy = Object.freeze({ isAllowed: allowed, open: () => showSettings() });
  function activate() {
    if (!allowed('analytics')) return;
    document.querySelectorAll('script[type="text/plain"][data-privacy-category="analytics"][data-src]').forEach(placeholder => {
      if (started.has(placeholder)) return;
      started.add(placeholder);
      const active = document.createElement('script');
      for (const [key,value] of Object.entries(placeholder.dataset)) {
        if (key !== 'src' && key !== 'privacyCategory') active.dataset[key] = value;
      }
      active.src = placeholder.dataset.src;
      active.async = true;
      placeholder.after(active);
    });
  }
  function notify() {
    window.dispatchEvent(new CustomEvent('omnidite:privacy-change', { detail: { analytics: allowed('analytics') } }));
    activate();
  }
  function clearTelemetry() {
    if (!hasAnalytics) return;
    const projects = [...document.querySelectorAll('script[data-privacy-category="analytics"][data-project]')].map(node => node.dataset.project);
    for (const project of projects) for (const suffix of ['visitor:v1','session:v1']) {
      try { localStorage.removeItem('omnidite:telemetry:' + project + ':' + suffix); } catch {}
    }
  }
  function choose(analytics) {
    const previous = allowed('analytics');
    choice = { version:1, analyticsConfigured:hasAnalytics, analytics:hasAnalytics && analytics && !signals(), updatedAt:new Date().toISOString() };
    try { localStorage.setItem(KEY, JSON.stringify(choice)); persisted = true; }
    catch { persisted = false; }
    if (!choice.analytics) clearTelemetry();
    open = false;
    settings = false;
    notify();
    render();
    if (focusReturn?.isConnected) focusReturn.focus();
    else launcher?.focus();
    if (previous && !allowed('analytics')) window.dispatchEvent(new Event('omnidite:privacy-withdrawn'));
  }
  function element(tag, cls, value) {
    const el = document.createElement(tag);
    if (cls) el.className = cls;
    if (value) el.textContent = value;
    return el;
  }
  function button(label, primary, handler) {
    const el = element('button', primary ? 'op-button op-primary' : 'op-button', label);
    el.type = 'button';
    el.addEventListener('click', handler);
    return el;
  }
  function showSettings() {
    focusReturn = document.activeElement;
    open = true; settings = true; render();
    mount.querySelector('h2')?.focus();
  }
  function render() {
    if (!mount) return;
    launcher.hidden = open;
    mount.replaceChildren();
    if (!open) return;
    const panel = element('section', 'op-panel');
    panel.setAttribute('aria-label', 'Privacy preferences');
    const copy = element('div','op-copy');
    const title = element('h2','op-title',settings ? 'Privacy preferences' : 'We value your privacy');
    title.tabIndex = -1;
    copy.append(title);
    copy.append(element('p', 'op-description', config.description ||
      (hasAnalytics ? 'We use essential browser storage and, with your permission, optional analytics. Manage your choices at any time.' :
      'Review how this site uses browser storage and similar technologies. Optional tracking is not enabled by this privacy control.')));
    if (settings) {
      const categories = element('div','op-categories');
      const essential = element('div','op-category');
      const essentialCopy = element('div');
      essentialCopy.append(element('strong','','Strictly necessary'), element('p','',config.essential || 'Required for the site to work and remember your privacy choice.'));
      essential.append(essentialCopy, element('span','op-active','Always active'));
      categories.append(essential);
      if (hasAnalytics) {
        const label = element('label','op-category');
        const categoryCopy = element('div');
        categoryCopy.append(element('strong','','Performance & analytics'), element('p','',config.analytics));
        analyticsInput = document.createElement('input');
        analyticsInput.type = 'checkbox';
        analyticsInput.checked = allowed('analytics');
        analyticsInput.disabled = signals();
        analyticsInput.setAttribute('aria-label','Allow performance and analytics');
        label.append(categoryCopy,analyticsInput); categories.append(label);
      } else {
        categories.append(element('p','op-note','No optional categories are currently configured for this site.'));
      }
      if (signals() && hasAnalytics) categories.append(element('p','op-note','Your browser privacy signal keeps optional analytics off.'));
      if (!persisted) categories.append(element('p','op-note','Your browser is blocking or has invalid preference storage. Your choice may need to be repeated.'));
      copy.append(categories);
    }
    if (config.policy) {
      const a = element('a','op-link', config.policyLabel || 'Privacy information');
      a.href = config.policy;
      copy.append(a);
    }
    const actions = element('div','op-actions');
    if (settings) {
      if (choice) actions.append(button('Close',false,() => { open=false; settings=false; render(); launcher.focus(); }));
      if (hasAnalytics) {
        actions.append(button('Reject non-essential',true,() => choose(false)),
                       button('Save preferences',true,() => choose(Boolean(analyticsInput?.checked))));
      } else actions.append(button('Continue with essential only',true,() => choose(false)));
    } else {
      actions.append(button('Manage preferences',false,showSettings));
      if (hasAnalytics) actions.append(button('Reject non-essential',true,() => choose(false)),button('Accept all',true,() => choose(true)));
      else actions.append(button('Continue with essential only',true,() => choose(false)));
    }
    panel.append(copy,actions); mount.append(panel);
  }
  function init() {
    if (mount) return;
    mount = element('div','op-root');
    mount.dataset.privacyUi = 'v1';
    if (config.theme === 'black') mount.classList.add('op-black');
    if (config.theme === 'green') mount.classList.add('op-green');
    if (config.theme === 'dark') mount.classList.add('op-dark');
    launcher = button('Privacy settings',false,showSettings);
    launcher.classList.add('op-launcher');
    const footer = config.footer ? document.querySelector(config.footer) : null;
    if (footer) { launcher.classList.add('op-footer-link'); footer.append(launcher); }
    else { mount.classList.add('op-floating'); document.body.append(launcher); if(config.theme) launcher.classList.add('op-'+config.theme); }
    document.body.append(mount);
    open = choice === null;
    if (!allowed('analytics')) clearTelemetry();
    render();
    activate();
  }
  addEventListener('storage', event => {
    if (event.key !== KEY && event.key !== null) return;
    choice = read();
    if (!allowed('analytics')) clearTelemetry();
    open = choice === null;
    settings = false;
    notify(); render();
  });
  if (document.readyState === 'loading') document.addEventListener('DOMContentLoaded',init,{once:true});
  else init();
})();
