const { contextBridge, ipcRenderer } = require('electron')

contextBridge.exposeInMainWorld('__BENCH_ELECTRON__', {
  getConfig: () => ipcRenderer.invoke('bench:get-config'),
  emit: (payload) => ipcRenderer.send('bench:event', payload),
  writeOutput: (payload) => ipcRenderer.invoke('bench:write-output', payload),
  captureScreenshot: (filePath) => ipcRenderer.invoke('bench:capture-screenshot', filePath),
  quit: () => ipcRenderer.send('bench:quit'),
})
