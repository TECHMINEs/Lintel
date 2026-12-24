// The one thing that the page gets: it may hand a message to the app. What the app does with it is written in message.mjs.
const { contextBridge, ipcRenderer } = require('electron');
if (location.protocol === 'storey-app:') contextBridge.exposeInMainWorld('storeyApp', { postMessage: (m) => ipcRenderer.send('page', m) });
