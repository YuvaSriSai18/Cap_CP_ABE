# WSL2 Runbook

Use the helper scripts in [/scripts](</d:/Projects/Capstone/CP-ABE/scripts>) to run the upgraded provider-based stack inside WSL2 Ubuntu.

Quick start:

```bash
cd ~/projects/CP-ABE
bash scripts/setup_wsl_base.sh
cp backend/.env.example backend/.env
cp fabric-gateway/.env.example fabric-gateway/.env
bash scripts/run_local_parallel.sh
```

Full stack:

```bash
bash scripts/run_fabric.sh
bash scripts/run_gateway.sh
bash scripts/run_ipfs.sh
```
