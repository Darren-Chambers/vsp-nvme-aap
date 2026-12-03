# vsp-nvme-aap

AAP project that allocates NVMe/FC namespaces from a Hitachi VSP One Block array to a RHEL host.

## What the job does

1. Reads the host NQN from `/etc/nvme/hostnqn` on the target host.
2. Creates DRS volumes (compression + deduplication) in the chosen pool.
3. Adds them as namespaces to an existing NVM subsystem, with a path for the host NQN.
4. Rescans NVMe on the host and shows `nvme list`.

## Prerequisites

- Host prepared for NVMe/FC (HBA NVMe enabled, `nvme_core.multipath=Y`) and zoned to the NVMe-mode array ports.
- An NVM subsystem on the array that already holds the host NQN and the array ports.

## Layout

| Path | Purpose |
| --- | --- |
| `nvme_allocate.yml` | The allocation job |
| `inventory/hosts.yml` | Inventory (used as an AAP inventory source) |
| `collections/requirements.yml` | `hitachivantara.vspone_block`, installed at project sync |
| `vars/storage_arrays.yml.example` | Copy to `vars/storage_arrays.yml` and populate (not committed) |
| `ansible_vault_vars/ansible_vault.yml.example` | Copy to `ansible_vault_vars/ansible_vault.yml`, populate and encrypt (not committed) |


## Setup

    cp vars/storage_arrays.yml.example vars/storage_arrays.yml
    cp ansible_vault_vars/ansible_vault.yml.example ansible_vault_vars/ansible_vault.yml
    # edit both, then:
    ansible-vault encrypt ansible_vault_vars/ansible_vault.yml

Neither populated file is committed (see `.gitignore`). Store the vault password
in AAP as a Vault credential and attach it to the job template.
