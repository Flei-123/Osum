// SPDX-License-Identifier: GPL-2.0-only
// Electron test app of tools/secretservice: reports where safeStorage keeps its key, encrypts a text on the first start
// and decrypts it on the next one. Never prints the text itself. Stays up until killed.
const { app, BrowserWindow, safeStorage } = require('electron');
const fs = require('fs');
const path = require('path');

const PLAIN = 'electron-plain-5127';

function report() {
    const file = path.join(app.getPath('userData'), 'cipher.bin');
    const available = safeStorage.isEncryptionAvailable();
    console.log(`SECDEMO backend=${safeStorage.getSelectedStorageBackend()} available=${available}`);
    if (!available) {
        return;
    }
    if (fs.existsSync(file)) {
        console.log(`SECDEMO decrypted=${safeStorage.decryptString(fs.readFileSync(file)) === PLAIN}`);
        return;
    }
    const cipher = safeStorage.encryptString(PLAIN);
    fs.writeFileSync(file, cipher);
    console.log(`SECDEMO encrypted version=${cipher.subarray(0, 3).toString()}`);
}

app.whenReady().then(async () => {
    const window = new BrowserWindow({ width: 420, height: 240 });
    await window.loadURL('data:text/html,<h1>SecDemo</h1>');
    console.log('SECDEMO window');
    try {
        report();
    } catch (error) {
        console.log(`SECDEMO error=${error}`);
    }
    console.log('SECDEMO done');
});
