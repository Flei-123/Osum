// SPDX-License-Identifier: GPL-2.0-only
// Electron test app of tools/xdgportal: opens a file through the dialog API (the portal path), prints what it got
// back and shows a notification. Stays up until killed.
const { app, BrowserWindow, Notification, dialog } = require('electron');
const fs = require('fs');

const DIALOG_DELAY_MS = 1500;

async function pickFile(window) {
    const result = await dialog.showOpenDialog(window, {
        title: 'Electron open',
        defaultPath: process.env.HOME,
        properties: ['openFile'],
    });
    if (result.canceled) {
        console.log('XDGDEMO electron cancelled');
        return;
    }
    const content = fs.readFileSync(result.filePaths[0], 'utf8').trim();
    console.log(`XDGDEMO electron picked=${result.filePaths[0]} content=${content}`);
    new Notification({ title: 'Electron picked a file', body: content }).show();
}

app.whenReady().then(async () => {
    const window = new BrowserWindow({ width: 420, height: 240 });
    await window.loadURL('data:text/html,<h1>XdgDemo Electron</h1>');
    console.log('XDGDEMO electron window');
    setTimeout(() => pickFile(window).catch((error) => console.log(`XDGDEMO electron error=${error}`)), DIALOG_DELAY_MS);
});
