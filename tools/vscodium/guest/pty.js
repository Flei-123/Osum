// The integrated terminal's path: node-pty, an interactive bash, one typed line.
const pty = require("/usr/share/codium/resources/app/node_modules.asar/node-pty");
const TYPE_AFTER_MS = 1000;
const LIMIT_MS = 10000;
const term = pty.spawn("/bin/bash", ["--norc", "--noprofile", "-i"], { cols: 80, rows: 24, cwd: "/home/dev", env: process.env });
let out = "";
const finish = verdict => {
  console.log("VSC pty " + verdict + " " + JSON.stringify(out.slice(0, 300)));
  term.kill("SIGKILL");
  process.exit(0);
};
term.onData(data => {
  out += data;
  // the typed line is echoed once, the output of echo is the second occurrence
  if (out.split("PTY_42").length > 1) finish("ok");
});
setTimeout(() => term.write("echo PTY_$((6*7))\r"), TYPE_AFTER_MS);
setTimeout(() => finish("timeout"), LIMIT_MS);
