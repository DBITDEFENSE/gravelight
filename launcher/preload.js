'use strict';
// The renderer's only door to the main process: a fixed list of calls and event streams.
const { contextBridge, ipcRenderer } = require('electron');

const CALLS = ['boot', 'status', 'requirements', 'feed', 'patchNotes', 'check', 'install', 'update', 'repair', 'prepare', 'cancel',
  'play', 'gameAction', 'uninstall', 'signOut', 'getSettings', 'setSettings', 'getGraphics', 'setGraphics', 'getPlaytime',
  'pickDir', 'openFolder', 'openExternal', 'win', 'ready', 'launcherStatus', 'launcherCheck', 'launcherRestart'];

const api = {};
for (const c of CALLS) api[c] = (...a) => ipcRenderer.invoke(c, ...a);
api.on = (channel, fn) => {
  if (!['progress', 'log', 'state', 'window', 'game', 'playtimeChanged', 'feed', 'guide', 'launcherUpdate'].includes(channel)) return () => {};
  const h = (_e, p) => fn(p);
  ipcRenderer.on(channel, h);
  return () => ipcRenderer.removeListener(channel, h);
};
contextBridge.exposeInMainWorld('launcher', api);
