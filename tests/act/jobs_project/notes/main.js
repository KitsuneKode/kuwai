const { app, BrowserWindow } = require("electron");

app.whenReady().then(() => new BrowserWindow({ width: 700, height: 500 }).loadFile("index.html"));
