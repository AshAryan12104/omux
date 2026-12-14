'use strict';

(() => {
  const byId = id => document.getElementById(id);
  const status = byId('status');
  const recoveryNotice = byId('workspace-recovery');
  const api = window.omux;
  if (!['win32','linux'].includes(api?.platform) || !api.electronVersion || !api.workspace || !api.terminal ||
      typeof window.Terminal !== 'function' || typeof window.FitAddon?.FitAddon !== 'function') {
    status.textContent = 'Desktop initialization failed. Rebuild the app and check the launch output.';
    return;
  }
  status.textContent = 'Desktop preview ready.';
  byId('runtime').textContent = `Electron ${api.electronVersion}`;

  const panes = new Map();
  const sessions = new Map();
  function shellName(profile) {
    if (api.platform === 'linux') return profile === 'bash' ? 'Bash' : 'System shell';
    if (profile.startsWith('wsl:')) return 'WSL — ' + profile.slice(4);
    return profile === 'cmd' ? 'Command Prompt' : 'PowerShell';
  }
  const newPane = profile => ({ id: crypto.randomUUID(), profile });
  const tabs = byId('tabs');
  const host = byId('panes');
  const picker = byId('profile');
  if (api.platform === 'linux') {
    picker.replaceChildren(new Option('Bash','bash'),new Option('System shell','sh'));
  }
  const workspaceControls = ['open-folder', 'new-tab', 'split-right', 'split-down'].map(byId);
  for (const control of workspaceControls) control.disabled = true;
  let workspace;
  const projects = new Map();
  const project = tab => projects.get(tab.folder || '') || {};
  function titles() {
    const names = new Map();
    const reserved = new Set(workspace.tabs.filter(t => t.name).map(t => t.name.toLowerCase()));
    for (const tab of [...workspace.tabs].sort((a,b) => a.order - b.order)) {
      const base = project(tab).repo || (tab.folder || workspace.folder)?.split(/[\\/]/).pop() || 'Home';
      let candidate = base;
      for (let i = 1; reserved.has(candidate.toLowerCase()); i++) candidate = base + ' ' + i;
      names.set(tab.id, tab.name || candidate);
      if (!tab.name) reserved.add(candidate.toLowerCase());
    }
    return names;
  }
  let refreshingProfiles = false;
  const activeTab = () => workspace.tabs.find(tab => tab.id === workspace.active);
  const leaves = tree => tree.id ? [tree] : [...leaves(tree.first), ...leaves(tree.second)];

  function report(error) {
    status.textContent = error.message;
    status.classList.add('error');
  }

  function save() { api.workspace.save(workspace).catch(report); }

  async function refreshWSLProfiles() {
    if (api.platform === 'linux') return;
    if (refreshingProfiles) return;
    refreshingProfiles = true;
    try {
      const distributions = await api.terminal.wslProfiles();
      const group = byId('wsl-profiles');
      const keys = distributions.map(name => 'wsl:' + name);
      if (keys.length === group.children.length && keys.every((key, index) => group.children[index].value === key)) return;
      const profile = picker.value;
      group.replaceChildren(...distributions.map((name, index) => new Option(name, keys[index])));
      group.hidden = !keys.length;
      picker.value = profile.startsWith('wsl:') && !keys.includes(profile) ? 'powershell' : profile;
    } catch (error) {
      console.warn('Could not refresh WSL profiles.', error);
    } finally {
      refreshingProfiles = false;
    }
  }

  function button(label, action) {
    const element = document.createElement('button');
    element.type = 'button';
    element.textContent = label;
    element.addEventListener('click', action);
    return element;
  }

  function fitPane(pane) {
    if (!pane.element.isConnected || !pane.view.clientWidth || !pane.view.clientHeight) return;
    pane.fit.fit();
    const cols = Math.min(500, pane.terminal.cols);
    const rows = Math.min(300, pane.terminal.rows);
    if (pane.session && (cols !== pane.cols || rows !== pane.rows)) {
      pane.cols = cols;
      pane.rows = rows;
      api.terminal.resize(pane.session, cols, rows).catch(report);
    }
  }

  function paneStatus(pane, state, message) {
    pane.element.dataset.state = state;
    updateStatuses();
    pane.status.textContent = message;
    pane.status.title = message;
    pane.status.classList.toggle('error', state === 'error');
    pane.retry.hidden = state !== 'error' && state !== 'exited';
  }

  async function startPane(pane) {
    if (pane.session) return;
    fitPane(pane);
    const id = crypto.randomUUID();
    pane.session = id;
    pane.cols = Math.min(500, pane.terminal.cols);
    pane.rows = Math.min(300, pane.terminal.rows);
    sessions.set(id, pane);
    paneStatus(pane, 'starting', 'Starting…');
    pane.terminal.options.disableStdin = true;
    try {
      const shell = await api.terminal.start({ id, folder: activeTab().folder, profile: pane.model.profile, cols: pane.cols, rows: pane.rows });
      if (!shell || pane.session !== id) return;
      pane.title.textContent = shell.name;
      pane.title.title = shell.name;
      pane.terminal.options.disableStdin = false;
      paneStatus(pane, 'running', shell.notice);
    } catch (error) {
      if (pane.session !== id) return;
      sessions.delete(id);
      pane.session = null;
      paneStatus(pane, 'error', error.message.replace(/^.*?Error: /, ''));
    }
  }

  api.terminal.onOutput((id, data) => {
    const pane = sessions.get(id);
    if (!pane) return;
    pane.lastActivity = Date.now();
    pane.feed(data);
  });
  api.terminal.onExit((id, code) => {
    const pane = sessions.get(id);
    if (!pane) return;
    sessions.delete(id);
    pane.session = null;
    paneStatus(pane, 'exited', `Shell exited (${code})`);
  });

  function markSelected() {
    const active = activeTab().active;
    for (const [id, pane] of panes) pane.element.classList.toggle('selected', id === active);
  }

  function selectPane(id) {
    const tab = activeTab();
    if (tab.active === id) return;
    tab.active = id;
    markSelected();
    save();
  }

  function createPane(model) {
    const element = document.createElement('section');
    element.className = 'terminal-pane';
    element.dataset.pane = model.id;
    element.dataset.profile = model.profile;
    const header = document.createElement('div');
    header.className = 'pane-header';
    const title = document.createElement('strong');
    title.textContent = shellName(model.profile);
    title.title = title.textContent;
    const paneMessage = document.createElement('span');
    paneMessage.className = 'pane-status';
    paneMessage.setAttribute('role', 'status');
    const view = document.createElement('div');
    view.className = 'terminal-view';
    const terminal = new window.Terminal({
      fontFamily: 'Cascadia Mono, Consolas, monospace', fontSize: 14, cursorBlink: true,
      theme: { background: '#101216', foreground: '#edf1f6' }, scrollback: 5000
    });
    const fit = new window.FitAddon.FitAddon();
    terminal.loadAddon(fit);
    const pane = { element, view, title, status: paneMessage, terminal, fit, model, session: null };
    let selecting = false;
    let snapshot = '';
    let queued = [];
    let size = 0;
    function release() {
      if (!selecting) return;
      selecting = false;
      snapshot = terminal.getSelection();
      if (queued.length) terminal.write(queued.join(''));
      queued = [];
      size = 0;
    }
    pane.feed = data => {
      if (selecting && (size += data.length) > 1048576) release();
      if (selecting) queued.push(data);
      else terminal.write(data);
    };
    view.addEventListener('pointerdown', event => {
      if (event.button !== 0) return;
      snapshot = '';
      selecting = true;
      window.addEventListener('pointerup', release, { once: true });
    });
    view.addEventListener('pointercancel', release);
    window.addEventListener('blur', release);
    pane.release = () => {
      window.removeEventListener('pointerup', release);
      window.removeEventListener('blur', release);
    };
    terminal.attachCustomKeyEventHandler(event => {
      const copy = event.ctrlKey && !event.altKey && event.key.toLowerCase() === 'c';
      const text = snapshot || terminal.getSelection();
      if (copy && text) {
        if (event.type === 'keydown') {
          event.preventDefault();
          api.workspace.copy(text).catch(report);
          snapshot = '';
        }
        return false;
      }
      if (event.type === 'keydown' && !['Shift','Control','Alt'].includes(event.key)) snapshot = '';
      return true;
    });
    pane.retry = button('Restart Shell', () => { startPane(pane); terminal.focus(); });
    pane.retry.hidden = true;
    const close = button('Close', () => closePane(model.id));
    close.setAttribute('aria-label', `Close ${shellName(model.profile)} pane`);
    close.setAttribute('aria-keyshortcuts', 'Control+Shift+W');
    close.title = 'Close active pane (Ctrl+Shift+W)';
    header.append(title, paneMessage, pane.retry, close);
    element.append(header, view);
    element.addEventListener('focusin', () => selectPane(model.id));
    element.addEventListener('pointerdown', () => selectPane(model.id));
    terminal.onData(value => {
      if (pane.session) {
        // Keep Unicode intact even when a pasted block needs multiple writes.
        for (const chunk of value.match(/[\s\S]{1,16384}/gu) ?? []) api.terminal.write(pane.session, chunk).catch(report);
      }
    });
    pane.observer = new ResizeObserver(() => fitPane(pane));
    pane.observer.observe(view);
    panes.set(model.id, pane);
    return pane;
  }

  function disposePane(model) {
    const pane = panes.get(model.id);
    if (!pane) return;
    if (pane.session) {
      sessions.delete(pane.session);
      api.terminal.close(pane.session).catch(report);
    }
    pane.observer.disconnect();
    pane.release();
    pane.terminal.dispose();
    panes.delete(model.id);
  }

  function renderTree(tree) {
    if (tree.id) return (panes.get(tree.id) ?? createPane(tree)).element;
    const split = document.createElement('div');
    split.className = `split ${tree.axis}`;
    const divider = document.createElement('div');
    divider.className = 'divider';
    divider.tabIndex = 0;
    divider.setAttribute('role', 'separator');
    divider.setAttribute('aria-label', 'Resize terminal panes');
    const across = tree.axis === 'columns';
    divider.setAttribute('aria-orientation', across ? 'vertical' : 'horizontal');
    divider.setAttribute('aria-valuemin', '15');
    divider.setAttribute('aria-valuemax', '85');
    const fitSplit = () => {
      split.style[across ? 'gridTemplateColumns' : 'gridTemplateRows'] =
        `minmax(0, ${tree.ratio}fr) 6px minmax(0, ${1 - tree.ratio}fr)`;
      divider.setAttribute('aria-valuenow', String(Math.round(tree.ratio * 100)));
    };
    const changeRatio = ratio => {
      tree.ratio = Math.min(0.85, Math.max(0.15, ratio));
      fitSplit();
    };
    fitSplit();
    divider.addEventListener('pointerdown', event => {
      if (event.button !== 0) return;
      divider.setPointerCapture(event.pointerId);
      event.preventDefault();
    });
    divider.addEventListener('pointermove', event => {
      if (!divider.hasPointerCapture(event.pointerId)) return;
      const bounds = split.getBoundingClientRect();
      changeRatio(across ? (event.clientX - bounds.left) / bounds.width : (event.clientY - bounds.top) / bounds.height);
    });
    divider.addEventListener('lostpointercapture', () => {
      save();
      panes.get(activeTab().active)?.terminal.focus();
    });
    divider.addEventListener('keydown', event => {
      const directions = across ? ['ArrowLeft', 'ArrowRight'] : ['ArrowUp', 'ArrowDown'];
      const index = directions.indexOf(event.key);
      if (index < 0) return;
      event.preventDefault();
      changeRatio(tree.ratio + (index === 0 ? -0.05 : 0.05));
      save();
    });
    split.append(renderTree(tree.first), divider, renderTree(tree.second));
    return split;
  }

  function freshTab(profile) {
    const tree = newPane(profile);
    return { id: crypto.randomUUID(), active: tree.id, tree, order: Math.max(-1, ...workspace.tabs.map(t => t.order ?? 0)) + 1 };
  }

  function confirmClose(models, action) {
    if (!models.some(model => panes.get(model.id)?.session)) return action();
    const dialog = byId('protect');
    if (dialog.open) return;
    dialog.returnValue = '';
    dialog.onclose = () => { if (dialog.returnValue === 'end') action(); };
    dialog.showModal();
  }

  function closeTab(tab) {
    confirmClose(leaves(tab.tree), () => removeTab(tab));
  }

  function removeTab(tab) {
    leaves(tab.tree).forEach(disposePane);
    const index = workspace.tabs.indexOf(tab);
    workspace.tabs.splice(index, 1);
    if (!workspace.tabs.length) workspace.tabs.push(freshTab(picker.value));
    if (workspace.active === tab.id) workspace.active = workspace.tabs[Math.min(index, workspace.tabs.length - 1)].id;
    render();
    save();
  }

  function closePane(id) {
    const tab = activeTab();
    if (tab.tree.id) { closeTab(tab); return; }
    confirmClose([{ id }], () => removePane(tab, id));
  }

  function removePane(tab, id) {
    function remove(tree) {
      if (tree.id) return tree.id === id ? null : tree;
      const first = remove(tree.first);
      const second = remove(tree.second);
      return first && second ? { ...tree, first, second } : first ?? second;
    }
    disposePane({ id });
    tab.tree = remove(tab.tree);
    if (tab.active === id) tab.active = leaves(tab.tree)[0].id;
    render();
    save();
  }

  function splitPane(axis) {
    const tab = activeTab();
    const next = newPane(picker.value);
    function split(tree) {
      if (tree.id) return tree.id === tab.active ? { axis, ratio: 0.5, first: tree, second: next } : tree;
      return { ...tree, first: split(tree.first), second: split(tree.second) };
    }
    tab.tree = split(tab.tree);
    tab.active = next.id;
    render();
    save();
  }

  function selectTab(tab) {
    workspace.active = tab.id;
    render();
    save();
  }

  function cycleTab(offset) {
    const items = workspace.tabs;
    const index = items.indexOf(activeTab());
    selectTab(items[(index + offset + items.length) % items.length]);
  }

  function cyclePane(offset) {
    const tab = activeTab();
    const items = leaves(tab.tree);
    const index = items.findIndex(pane => pane.id === tab.active);
    const next = items[(index + offset + items.length) % items.length];
    selectPane(next.id);
    panes.get(next.id)?.terminal.focus();
  }

  function updateStatuses() {
    if (!workspace) return;
    workspace.tabs.forEach((tab, index) => {
      const select = tabs.children[index]?.firstElementChild;
      if (!select) return;
      const states = leaves(tab.tree).map(model => {
        const pane = panes.get(model.id);
        if (!pane) return 'Ready';
        const state = pane.element.dataset.state;
        if (state === 'running') return Date.now() - pane.lastActivity < 15000 ? 'Running' : 'Idle';
        return ({ error: 'Error', exited: 'Done', starting: 'Starting' })[state] || 'Ready';
      });
      const status = ['Error', 'Running', 'Starting', 'Idle', 'Ready', 'Done'].find(value => states.includes(value));
      if (select.dataset.status !== status) {
        select.dataset.status = status;
        select.setAttribute('aria-label', select.textContent + ', ' + status);
      }
    });
  }

  async function readBranch() {
    if (!workspace) return;
    const current = workspace;
    const keys = new Set(workspace.tabs.map(tab => tab.folder || ''));
    await Promise.all(Array.from(keys, async key => {
      const info = await api.workspace.branch(key);
      if (workspace === current) projects.set(key,info);
    }));
    if (workspace !== current) return;
    const { folder, branch } = project(activeTab());
    if (!folder) return;
    const names = titles();
    workspace.tabs.forEach((tab,i) => {
      const label = tabs.children[i].firstElementChild;
      label.textContent = names.get(tab.id);
      label.title = label.textContent + ' · ' + project(tab).folder;
      label.dataset.detail = [project(tab).branch,project(tab).folder].filter(Boolean).join(' · ');
      delete label.dataset.status;
    });
    updateStatuses();
    byId('folder').textContent = folder;
    byId('folder').title = folder;
    byId('branch').textContent = branch;
    byId('branch').hidden = !branch;
  }
  const naming = byId('naming');
  byId('rename').onclick = () => {
    byId('workspace-name').value = activeTab().name || '';
    naming.returnValue = '';
    naming.showModal();
  };
  naming.onclose = () => {
    if (naming.returnValue !== 'save') return;
    activeTab().name = byId('workspace-name').value.trim();
    render();
    save();
  };
  for (const [id, offset] of [['up', -1], ['down', 1]]) {
    byId(id).onclick = () => {
      const index = workspace.tabs.indexOf(activeTab());
      if (!workspace.tabs[index + offset]) return;
      workspace.tabs.splice(index + offset, 0, ...workspace.tabs.splice(index, 1));
      render();
      save();
    };
  }

  function render() {
    tabs.replaceChildren(...workspace.tabs.map((tab, index) => {
      const item = document.createElement('div');
      item.className = 'tab';
      const select = button(titles().get(tab.id), () => selectTab(tab));
      select.title = project(tab).folder || tab.folder || workspace.folder || 'Home';
      select.dataset.detail = [project(tab).branch,select.title].filter(Boolean).join(' · ');
      select.setAttribute('aria-current', String(tab.id === workspace.active));
      const close = button('×', () => closeTab(tab));
      close.setAttribute('aria-label', `Close terminal tab ${index + 1}`);
      item.append(select, close);
      return item;
    }));
    const tab = activeTab();
    host.replaceChildren(renderTree(tab.tree));
    for (const model of leaves(tab.tree)) {
      const pane = panes.get(model.id);
      if (!pane.terminal.element) {
        pane.terminal.open(pane.view);
        startPane(pane);
      }
      fitPane(pane);
    }
    markSelected();
    panes.get(tab.active)?.terminal.focus();
    const limit = workspace.tabs.flatMap(tab => leaves(tab.tree)).length >= 16;
    for (const id of ['new-tab', 'split-right', 'split-down']) byId(id).disabled = limit;
    const index = workspace.tabs.indexOf(tab);
    byId('up').disabled = index === 0;
    byId('down').disabled = index === workspace.tabs.length - 1;
    byId('rename').disabled = false;
    tabs.children[index].scrollIntoView({ block: 'nearest' });
    updateStatuses();
    byId('add-project').disabled = limit;
    const directory = tab.folder || workspace.folder || '';
    if (byId('folder').dataset.folder !== directory) {
      byId('folder').dataset.folder = directory;
      readBranch().catch(report);
    }
  }

  byId('open-folder').addEventListener('click', async event => {
    const control = event.currentTarget;
    control.disabled = true;
    try {
      const next = await api.workspace.open();
      if (!next) return;
      for (const pane of panes.values()) disposePane(pane.model);
      workspace = next;
      workspace.tabs[0].order = 0;
      projects.clear();
      delete byId('folder').dataset.folder;
      recoveryNotice.hidden = true;
      status.classList.remove('error');
      status.textContent = 'Desktop preview ready.';
      render();
    } catch (error) { report(error); }
    finally { control.disabled = false; }
  });
  byId('add-project').onclick = async () => {
    try {
      const folder = await api.workspace.choose();
      if (folder && !byId('new-tab').disabled) appendTab(folder);
    } catch (error) { report(error); }
  };
  byId('new-tab').addEventListener('click', () => appendTab(activeTab().folder));
  function appendTab(folder) {
    const tab = freshTab(picker.value);
    if(folder) tab.folder = folder;
    workspace.tabs.push(tab);
    workspace.active = tab.id;
    render();
    save();
  }
  byId('split-right').addEventListener('click', () => splitPane('columns'));
  byId('split-down').addEventListener('click', () => splitPane('rows'));
  picker.addEventListener('focus', refreshWSLProfiles);
  const shortcuts = new Map([
    ['t', () => byId('new-tab').click()],
    ['d', () => byId('split-right').click()],
    ['e', () => byId('split-down').click()],
    ['w', () => closePane(activeTab().active)]
  ]);
  document.addEventListener('keydown', event => {
    if (document.querySelector("dialog[open]") || naming.open || !workspace || !event.ctrlKey || event.altKey || event.metaKey || event.isComposing || event.defaultPrevented) return;
    const offset = event.key === 'PageUp' ? -1 : event.key === 'PageDown' ? 1 : 0;
    const action = offset ? () => (event.shiftKey ? cyclePane : cycleTab)(offset)
      : event.shiftKey && shortcuts.get(event.key.toLowerCase());
    if (!action) return;
    event.preventDefault();
    event.stopPropagation();
    if (!event.repeat) action();
  }, true);

  // Only capture xterm's rendered buffer while a device is paired.
  window.addEventListener('omux-snapshot', () => {
    if (!workspace) return;
    const names = titles();
    const frames = [];
    for (const tab of workspace.tabs) {
      for (const model of leaves(tab.tree)) {
        const pane = panes.get(model.id);
        if (!pane?.session) continue;
        const buffer = pane.terminal.buffer.active;
        const lines = [], scrollback = [];
        let budget = 100000;
        for (let row = buffer.length - 1; row >= Math.max(0,buffer.baseY - 400); row--) {
          const text = buffer.getLine(row)?.translateToString(true) || '';
          budget -= text.length + 2;
          if (budget < 0) break;
          (row < buffer.baseY ? scrollback : lines).unshift(text);
        }
        frames.push({id:pane.session,workspaceID:tab.id,workspaceName:names.get(tab.id),
          profile:model.profile,gitBranch:project(tab).branch || '',isRunning:true,lines,scrollback,
          activity:Date.now() - pane.lastActivity < 15000 ? 'running' : 'idle'});
      }
    }
    api.phone('frames',frames).catch(report);
  });

  api.workspace.load().then(({ recovery, ...data }) => {
    workspace = data;
    workspace.tabs.forEach((tab, i) => { tab.order ??= i; });
    setInterval(updateStatuses, 1500);
    setInterval(() => readBranch().catch(report), 15000);
    window.addEventListener('focus', () => readBranch().catch(report));

    if (recovery) {
      recoveryNotice.textContent = recovery === 'backup'
        ? 'Recovered the previous workspace layout.'
        : 'The saved workspace layout could not be read. Opened a fresh workspace.';
      recoveryNotice.hidden = false;
    }
    byId('open-folder').disabled = false;
    render();
    void refreshWSLProfiles();
  }).catch(report);
})();
