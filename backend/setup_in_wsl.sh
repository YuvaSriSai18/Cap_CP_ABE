#!/bin/bash
set -euo pipefail
sudo apt update
sudo apt install -y build-essential libgmp-dev libssl-dev swig git python3-venv python3-pip pkg-config libffi-dev python3-dev autoconf automake libtool
python3 -m venv ~/cpabe-venv
. ~/cpabe-venv/bin/activate
pip install --upgrade pip setuptools wheel
# Build and install PBC library (needed by Charm)
cd /tmp
rm -rf pbc-0.5.14 pbc-0.5.14.tar.gz
wget https://crypto.stanford.edu/pbc/files/pbc-0.5.14.tar.gz
tar xzf pbc-0.5.14.tar.gz
cd pbc-0.5.14
./configure
make -j"$(nproc)"
sudo make install
sudo ldconfig

# Clone Charm locally and run configure, then install
cd /tmp
rm -rf charm
git clone https://github.com/JHUISI/charm.git
cd charm
chmod +x configure.sh || true
./configure.sh
python3 -m pip install .
# Run Pedersen setup script from project
python3 /mnt/c/Users/Deepa/Downloads/CP-ABE-main/CP-ABE-main/backend/run_pedersen.py
