echo ==PATH==
echo path=$PATH
which git python3 gcc make node npm ssh bash
echo ==VERSIONS==
git --version
python3 --version
gcc --version
make --version
node --version
npm --version
ssh -V
echo ==CLONE==
cd
git config --global user.name tester
git config --global user.email tester@example.invalid
git clone https://10.0.2.2:__GIT_PORT__/git/project.git
cd project
echo ==BUILD==
echo '/* changed on the device */' >> main.c
make
./hello
echo ==VENV==
python3 -m venv .venv
.venv/bin/pip install devhello
.venv/bin/devhello
echo ==BASHVENV==
bash -c '. .venv/bin/activate && devhello && command -v python'
echo ==SCRIPT==
./tool.py
echo ==PIPSYSTEM==
pip3 install devhello
echo pip-system-rc=$?
echo ==NPM==
npm install -g /srv/devnode-1.0.0.tgz
devnode
which devnode
echo ==PUSH==
git add main.c
git commit -m 'change on the device'
git push
echo ==DONE==
exit
