// How VS Code resolves the shell environment: an interactive login shell, detached, a marker on stdout.
const cp = require("child_process");
const LIMIT_MS = 30000;
const started = Date.now();
const command = `'${process.execPath}' -p '"MARK" + process.env.HOME + "MARK"'`;
const shell = cp.spawn("/bin/bash", ["-i", "-l", "-c", command], { detached: true, stdio: ["ignore", "pipe", "ignore"], env: process.env });
let out = "";
shell.stdout.on("data", data => { out += data; });
const finish = verdict => {
  console.log(`VSC env ${verdict} ms=${Date.now() - started}`);
  process.exit(0);
};
shell.on("close", code => finish(code === 0 && out.includes("MARK/home/devMARK") ? "ok" : `failed code=${code}`));
setTimeout(() => finish("timeout"), LIMIT_MS);
