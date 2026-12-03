# VSP One Block NVMe/FC Allocation for AAP

Allocates NVMe/FC storage from a Hitachi VSP One Block array to a Red Hat
Enterprise Linux host using Red Hat Ansible Automation Platform (AAP).
A survey lets the operator pick the array, the number and size of
namespaces, and the target host. The job creates the volumes, presents them
to the host's NVM subsystem, rescans the host and shows the result.

---

## Project Structure

    vsp-nvme-aap/
    ├── .gitignore
    ├── LICENSE
    ├── README.md
    ├── nvme_allocate.yml                  # The allocation job
    ├── collections/
    │   └── requirements.yml               # hitachivantara.vspone_block
    ├── inventory/
    │   └── hosts.yml                      # Example inventory (optional)
    ├── vars/
    │   └── storage_arrays.yml.example     # Copy to storage_arrays.yml and populate
    ├── ansible_vault_vars/
    │   └── ansible_vault.yml.example      # Copy to ansible_vault.yml, populate, encrypt
    └── scripts/
        ├── rhel_nvmefc_setup.sh           # One-off RHEL host preparation for NVMe/FC
        └── nvmepaths.sh                   # Shows each namespace and its paths

---

## What the Job Does

1. Reads the host NQN from `/etc/nvme/hostnqn` on the target host, so volumes
   are always presented to the host's real identity.
2. Checks the chosen array is configured for NVMe and that its REST API
   answers within 10 seconds.
3. Creates the requested number of DRS volumes (compression + deduplication)
   in the array's pool.
4. Finds the NVM subsystem on the array that holds the host NQN, and adds
   the volumes to it as namespaces with a host-namespace path for that NQN.
5. Rescans NVMe on the host and prints a summary plus `nvme list`.

New namespaces appear on the host automatically; no reboot or manual rescan
is needed.

---

## Prerequisites

### Software

- Red Hat Ansible Automation Platform 2.5+
- An execution environment containing the `hitachivantara.vspone_block`
  collection (or allow project sync to install it from
  `collections/requirements.yml`)
- RHEL 8 or 9 host with an Emulex (lpfc) or QLogic (qla2xxx) FC HBA

### Storage and SAN (one-off)

These are done once per host, using your usual tools (VSP 360, CCI or the
embedded GUI):

1. Set two array ports to **NVMe** port mode.
2. Zone each host HBA WWPN to one NVMe port per fabric.
3. Create an **NVM subsystem** on those ports with host mode `LINUX/IRIX`
   and namespace security enabled, and register the host's NQN on it.
   The simplest way is to create an FC-NVMe server in VSP 360 and attach
   one volume to it; VSP 360 creates the subsystem for you.
   The job finds this subsystem automatically from the host NQN; you do
   not need to record its ID or name. Alternatively, skip this step and
   launch with **Create NVM subsystem if missing = Yes**: the job then
   creates `<HOSTNAME>-NVME` on the array's `nvme_ports` (host mode Linux,
   namespace security on). Zoning (step 2) is still required.

> The host NQN registered on the array must match `/etc/nvme/hostnqn` on
> the host exactly. A mismatch is the most common reason a host sees no
> namespaces.

---

## Setup

### 1. Prepare the RHEL host (one-off)

Copy `scripts/rhel_nvmefc_setup.sh` to the host and run it as root:

    sudo ./rhel_nvmefc_setup.sh

It is safe to re-run. It:

- installs `nvme-cli`
- enables NVMe on the FC HBA driver
- enables native NVMe multipath (`nvme_core.multipath=Y`)
- sets round-robin I/O for Hitachi NVM subsystems (udev rule)
- enables reconnect at boot
- prints the host NQN and HBA WWPNs you need for steps 2 and 3 above

Reboot if it says so. `dm-multipath` is left running for any SCSI LUNs;
native NVMe multipath handles the NVMe namespaces.

### 2. Create the project in AAP

Navigate to **Projects** and create:

| Field | Value |
|---|---|
| Name | VSP NVMe Allocate |
| Source control type | Git |
| Source control URL | URL of this repository |
| Source control branch | main |
| Execution environment | One containing `hitachivantara.vspone_block` |
| Options | Leave **Clean** and **Delete** unticked |

Save and let it sync. Note the **Playbook directory** shown on the project
page (for example `_42__vsp_nvme_allocate`).

### 3. Add your site files to the project folder

The populated files are never committed to Git. Create them inside the
project folder on the AAP controller host, as the user that runs AAP:

    cd <project base path>/<playbook directory>
    cp vars/storage_arrays.yml.example vars/storage_arrays.yml
    cp ansible_vault_vars/ansible_vault.yml.example ansible_vault_vars/ansible_vault.yml

Edit `vars/storage_arrays.yml` with your arrays (see the reference below),
then add the array logins to `ansible_vault_vars/ansible_vault.yml` and
encrypt it:

    ansible-vault encrypt ansible_vault_vars/ansible_vault.yml

Because **Clean** and **Delete** are off, these files survive project syncs.

### 4. Create the credentials

| Credential | Type | Contents |
|---|---|---|
| Vault | Vault | The password used with `ansible-vault encrypt` |
| Host login | Machine | root (or a sudo user) for the RHEL host |

### 5. Create the job template

| Field | Value |
|---|---|
| Name | VSP NVMe Allocate |
| Inventory | An inventory containing the RHEL host |
| Project | VSP NVMe Allocate |
| Playbook | nvme_allocate.yml |
| Execution environment | As for the project |
| Credentials | The Vault and Machine credentials from step 4 |

### 6. Add the survey

| Question | Variable | Type | Choices / Default |
|---|---|---|---|
| Storage array | storage_array | Multiple choice | One line per array, **serial first**, e.g. `123456 · B28` |
| Target host | target_host | Text or multiple choice | Host name as it appears in the inventory |
| Number of namespaces | ns_count | Integer (1–16) | 1 |
| Size per namespace | ns_size | Multiple choice | 6GB, 10GB, 20GB, 50GB |
| Volume name prefix | ns_prefix | Text | e.g. HOST1-NVME-AAP (no trailing dash) |
| Create NVM subsystem if missing | create_nvm_subsystem | Multiple choice | No, Yes (default **No**) |

Enable the survey, then launch the template.

---

## Verifying on the Host

    nvme list                       # one /dev/nvmeXnY per namespace
    nvme list-subsys /dev/nvme1n1   # paths and ANA state (live optimized)
    ./scripts/nvmepaths.sh          # every namespace with its paths

A healthy setup shows one Hitachi subsystem with two `fc` paths, both
`live optimized`, and I/O policy `round-robin`:

    cat /sys/class/nvme-subsystem/nvme-subsys*/iopolicy

---

## Variable Reference

### vars/storage_arrays.yml

Copied from `vars/storage_arrays.yml.example`. Not committed to Git.

| Key | Description |
|---|---|
| model | Shown in the job summary |
| site | Shown in the job summary |
| address | REST API management address of the array |
| nvme_ports | NVMe-mode ports (`[]` if none); picks between several matching subsystems and is used when creating one |
| pool_id | DP pool for new volumes |

Check the address before use:

    curl -k https://<address>/ConfigurationManager/configuration/version

### ansible_vault_vars/ansible_vault.yml

Copied from `ansible_vault_vars/ansible_vault.yml.example`. Not committed to Git.

| Variable | Description |
|---|---|
| vault_array_credentials.<serial>.username | Array user |
| vault_array_credentials.<serial>.password | Array password |

---

## Troubleshooting

| Symptom | Cause / fix |
|---|---|
| Job fails at *Read /etc/nvme/hostnqn* with `Permission denied` | Machine credential missing or wrong on the job template |
| *Cannot reach … REST API* | Wrong `address` in `storage_arrays.yml`, or no route from the execution environment |
| *No NVM subsystem on … has host NQN* | Host not registered on that array: register it in VSP 360, or launch with *Create NVM subsystem if missing = Yes* |
| *on more than one NVM subsystem* | Set `nvme_ports` for the array so only one matching subsystem uses those ports |
| *has no nvme_ports* | Creation requested on an array with `nvme_ports: []` |
| Host shows no namespaces; `nvme discover` returns 0 records | Host NQN on the array does not match `/etc/nvme/hostnqn` |
| No `NVME RPORT` lines in `/sys/class/scsi_host/host*/nvme_info` | Zoning: host WWPNs not zoned to the NVMe-mode ports |
| Only one path per namespace | One fabric's zone missing or not enabled |
| I/O policy shows `numa` | Run `scripts/rhel_nvmefc_setup.sh` (installs the round-robin udev rule) |

Manual connection, if a subsystem does not appear after zoning:

    grep -E 'LPORT|RPORT' /sys/class/scsi_host/host*/nvme_info
    nvme connect-all -t fc -a nn-0x<RPORT WWNN>:pn-0x<RPORT WWPN> \
                           -w nn-0x<LPORT WWNN>:pn-0x<LPORT WWPN>

Removing a volume created by a failed run (DRS volumes need capacity-saving
data cleared on delete):

    raidcom delete ldev -ldev_id <ldev> -operation initialize_capacity_saving -s <serial> -I<instance>

---

## Notes

- The NVM subsystem is matched on the host NQN, not on ports: several
  subsystems can share the same ports. The job then addresses it by name,
  because the collection rejects subsystem ID 0 as "not provided".
- Sizes are binary: `10GB` creates a 10 GiB volume (shown as 10.74 GB by
  `nvme list`).
- Volumes are created as DRS (compression + deduplication). Thin Image
  snapshots of DRS volumes require Thin Image Advanced.
- Never commit `vars/storage_arrays.yml` or
  `ansible_vault_vars/ansible_vault.yml`; both are listed in `.gitignore`.

---

## License

Apache License 2.0. See [LICENSE](LICENSE).
