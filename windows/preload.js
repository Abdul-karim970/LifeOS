const { contextBridge, ipcRenderer } = require('electron');
const initial = ipcRenderer.sendSync('lifeos:initial');
contextBridge.exposeInMainWorld('__lifeosInitialState', initial);
// The shared, unmodified LifeOS HTML already uses this host protocol.
contextBridge.exposeInMainWorld('webkit', {messageHandlers: {lifeos: {
  postMessage(message) {
    const result = ipcRenderer.sendSync('lifeos:message', message);
    if (result !== true) throw new Error(String(result || 'Native operation failed'));
  }
}}});
