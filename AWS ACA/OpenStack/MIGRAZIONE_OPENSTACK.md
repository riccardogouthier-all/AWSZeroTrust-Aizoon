# Migrazione del laboratorio da AWS (v4.0) a OpenStack

**Base di partenza:** `AWS ACA/Agosta/v4.0` (commit `a99bc48`, 4 dicembre 2026)
**Obiettivo:** stesso laboratorio (WAF + Juice Shop + Wazuh, Terraform + Ansible + Checkov) su OpenStack
**Data:** 10 dicembre 2026

---

## 0. Prerequisiti da chiarire con il docente

Senza queste risposte non si può fissare il Terraform né la pipeline.

| # | Domanda | Perché serve | Impatto se la risposta è "no" |
|---|---|---|---|
| 1 | L'endpoint API (Keystone/Nova/Neutron) è raggiungibile da Internet? | I runner di GitHub Actions girano su Internet | Serve un runner self-hosted dentro la rete della scuola, oppure plan/apply solo da locale |
| 2 | Quote del progetto: vCPU, RAM, volumi, floating IP | Il SIEM richiede almeno 2 vCPU / 8 GiB e 50 GiB di disco; totale minimo circa 4 vCPU / 12 GiB | Ridurre il disco Wazuh o usare un flavor più grande solo per il SIEM |
| 3 | Nome della rete esterna (pool dei floating IP) | Serve al router e al floating IP del WAF | — |
| 4 | Immagine Ubuntu 24.04 (o 22.04) disponibile in Glance | Sostituisce l'AMI Canonical | Caricare un'immagine cloud Ubuntu, se è permesso |
| 5 | Flavor disponibili (nomi, vCPU, RAM, disco) | Sostituiscono t3.small e m7i-flex.large | — |
| 6 | Servizi presenti: Swift (anche con API S3), Octavia, Barbican, cifratura dei volumi Cinder | Decide il backend dello state e la cifratura dei dischi | State locale o backend HTTP; dischi non cifrati |
| 7 | Metodo di autenticazione: application credential, utente/password, `clouds.yaml` | Serve alla CI e a Terraform | — |
| 8 | Il Red Team attacca da Internet o dalla rete interna? | Decide i CIDR ammessi su 443 | — |
| 9 | Le VM hanno uscita verso Internet (apt, Docker Hub, packages.wazuh.com)? | Bootstrap di Docker, Juice Shop, ModSecurity e Wazuh | Mirror locale o immagini preinstallate |
| 10 | Si possono creare utenti Keystone o progetti aggiuntivi? | Accesso separato per il Blue Team | Accesso Blue solo via SSH e Wazuh |

---

## 1. Nuova struttura proposta

Non modificare la v4.0: resta il riferimento AWS funzionante. Creare una cartella nuova copiando solo ciò che si porta.

```
AWS ACA/Agosta/v4.0/          # invariata, riferimento AWS
OpenStack/v5.0/               # nuova
├── project/                  # Terraform provider openstack
│   ├── versions.tf
│   ├── variables.tf
│   ├── network.tf
│   ├── security.tf
│   ├── compute.tf
│   ├── outputs.tf
│   ├── terraform.tfvars.json.example
│   └── scripts/              # copiati dalla v4.0, ripuliti da AWS
├── ansible/
│   ├── ansible.cfg           # nuovo
│   ├── inventory.yml.j2      # nuovo, generato dagli output Terraform
│   └── site.yml              # adattato
├── cyber/                    # copiato invariato
├── tools/                    # script Python riscritti senza boto3/SSM
└── README.md
```

---

## 2. Terraform

### 2.1 File da eliminare (nessun equivalente o non necessari)

| File v4.0 | Contenuto | Motivo |
|---|---|---|
| `project/iam.tf` | Ruoli EC2, instance profile, policy SSM/CloudWatch/Parameter Store | IAM per istanza non esiste in OpenStack |
| `project/blue-team.tf` | Utenti `blue-team`/`blue-verifica`, gruppo, MFA, documento SSM `BlueDefence`, log group | Basato su IAM e SSM; sostituito da accesso SSH (sez. 5) |
| `project/monitoring.tf` | 14 allarmi CloudWatch, SNS, SQS, log group | Il monitoraggio resta su Wazuh (sez. 4.3) |
| `project/cost-protection.tf` | Budget AWS con stop automatico delle EC2 | Non applicabile a un cloud privato |
| `project/storage.tf` | Bucket Flow Logs, AWS Backup (vault, plan, selection), lifecycle | Nessun Flow Logs in Neutron; backup ripensato (sez. 2.4) |
| `backend/main.tf`, `backend/github-actions.tf` | Bucket di state S3 e provider OIDC GitHub | Backend e autenticazione cambiano (sez. 2.3 e 6) |
| `project/.terraform.lock.hcl` | Lock del provider AWS | Da rigenerare con il provider OpenStack, includendo le piattaforme `linux_amd64` e quella locale (`terraform providers lock -platform=...`); sulla v4.0 il run è fallito proprio per il checksum Linux mancante |

### 2.2 File da riscrivere

#### `versions.tf`

- Provider `hashicorp/aws ~> 6.0` → `terraform-provider-openstack/openstack` (fissare una versione, es. `~> 3.0`, dopo averla verificata).
- Togliere `default_tags`: in OpenStack si usano `tags` o `metadata` sulle singole risorse.
- Rimuovere i data source AWS:
  - `aws_caller_identity` → nessun equivalente diretto; eventualmente `openstack_identity_auth_scope_v3` per leggere progetto e utente.
  - `aws_availability_zones` → non serve (o `availability_zone` fissa da variabile).
  - `aws_ssm_parameter.ubuntu` → `data "openstack_images_image_v2"` con `name` o `most_recent = true`.
- Aggiungere `data "openstack_networking_network_v2" "external"` per la rete esterna.
- Backend: vedi 2.3.

#### `variables.tf`

| Variabile v4.0 | Azione |
|---|---|
| `region` (default `us-east-1`) | Diventa la region OpenStack (spesso `RegionOne`), senza default AWS |
| `project` (default `aizoon-personal`) | Cambiare il default, es. `aizoon-lab` |
| `instance_profile`, `backup_role_name` | Eliminare |
| `tester_ipv4_cidrs` | Mantenere, con la stessa validazione |
| `logs_bucket_via_cli` | Eliminare |
| `juice_shop_image`, `waf_image`, `wazuh_series` | Mantenere invariate (digest già fissati) |
| `configure_with_ansible` | Mantenere o togliere: su OpenStack conviene usare sempre Ansible |
| `budget_monthly_usd` | Eliminare |
| `enable_blue_team` | Ridefinire: crea o meno le chiavi e l'utente Blue sul bastion |
| **Nuove** | `external_network`, `image_name`, `flavor_waf`, `flavor_web`, `flavor_siem`, `keypair_public_key` (o nome di una keypair esistente), `availability_zone`, `dns_nameservers`, `admin_ssh_cidrs` |

#### `network.tf`

| AWS v4.0 | OpenStack |
|---|---|
| `aws_vpc` 10.20.0.0/16 | `openstack_networking_network_v2` (le reti Neutron non hanno CIDR proprio) |
| `aws_subnet` public 10.20.1.0/24 | `openstack_networking_subnet_v2`, `cidr = 10.20.1.0/24`, `dns_nameservers` |
| `aws_subnet` private 10.20.2.0/24 | `openstack_networking_subnet_v2`, `cidr = 10.20.2.0/24` |
| `aws_internet_gateway` + `aws_nat_gateway` + `aws_eip` del NAT | **Un solo** `openstack_networking_router_v2` con `external_network_id`: fa SNAT per entrambe le subnet |
| `aws_route_table` ×2 + `aws_route_table_association` ×2 | `openstack_networking_router_interface_v2` ×2 (una per subnet) |
| `aws_vpc_endpoint` S3 | Eliminare |
| `aws_flow_log` | Eliminare (sez. 4.4) |

Nota: su AWS la separazione "pubblica/privata" la fanno le route table. Su OpenStack entrambe le subnet escono dallo stesso router; la differenza è solo che il WAF ha un floating IP. L'isolamento della subnet privata lo garantiscono i security group.

#### `security.tf`

- `aws_security_group` → `openstack_networking_secgroup_v2` (uno per ruolo: waf, web, siem, più bastion se previsto).
- `aws_vpc_security_group_ingress_rule` / `egress_rule` → `openstack_networking_secgroup_rule_v2` con `direction`, `protocol`, `port_range_min/max`, `remote_ip_prefix` o `remote_group_id`.
- **Attenzione:** i security group OpenStack nascono con regole di **egress tutto aperto** (IPv4 e IPv6). Per replicare l'egress ristretto della v4.0 usare `delete_default_rules = true` e ricreare esplicitamente le regole di uscita.
- `aws_default_security_group` (che svuota il gruppo di default della VPC) → nessun equivalente diretto; basta non assegnare il gruppo `default` alle porte.

Regole da riportare (identiche alla v4.0):

| Da | Verso | Porta | Note |
|---|---|---|---|
| `tester_ipv4_cidrs` | WAF | 443/tcp | |
| WAF | WEB | 3000/tcp | ingress su WEB + egress su WAF |
| WEB, WAF | SIEM | 1514–1515/tcp | agenti Wazuh |
| tutti | 0.0.0.0/0 | 80, 443/tcp | apt, Docker, Wazuh |
| **nuova** `admin_ssh_cidrs` | bastion (o WAF) | 22/tcp | sostituisce SSM |
| **nuova** bastion (o WAF) | WEB, SIEM | 22/tcp | Ansible via jump host |
| **nuova** tutti | resolver DNS | 53/udp-tcp | su AWS il resolver VPC era implicito; verificare quello di Neutron |

#### `compute.tf`

- `aws_instance` ×3 → `openstack_compute_instance_v2` ×3 (`for_each = local.hosts`).
- Indirizzi fissi 10.20.1.10 / 10.20.2.10 / 10.20.2.11: creare prima `openstack_networking_port_v2` con `fixed_ip` e `security_group_ids`, poi collegarle all'istanza con `network { port = ... }`.
- `ami` → `image_id` dal data source Glance.
- `instance_type` → `flavor_name` da variabile.
- `user_data_base64 = base64gzip(...)` → `user_data` in chiaro: verificare che il cloud-init dell'immagine accetti gzip, altrimenti togliere la compressione.
- `user_data_replace_on_change` → nel provider OpenStack un cambio di `user_data` forza già la sostituzione: stesso rischio documentato in `progressi.md`, revisionare sempre il plan.
- `iam_instance_profile`, `metadata_options` (IMDSv2), `monitoring`, `ebs_optimized` → eliminare.
- `root_block_device` gp3 cifrato → `block_device` da immagine su volume Cinder (`source_type = "image"`, `destination_type = "volume"`, `volume_size`, `delete_on_termination = true`), con un `volume_type` cifrato se esiste.
- Aggiungere `key_pair` (risorsa `openstack_compute_keypair_v2` o keypair esistente).
- `aws_eip` + `aws_eip_association` del WAF → `openstack_networking_floatingip_v2` (pool = rete esterna) + `openstack_networking_floatingip_associate_v2` sulla porta del WAF.
- `local.common_env`: `WAF_PUBLIC` prende l'indirizzo del floating IP; `REGION` si può togliere se nessuno script lo usa più.
- `depends_on`: sostituire NAT/IAM con `router_interface` e porte.

#### `outputs.tf`

| Output v4.0 | Azione |
|---|---|
| `waf_ip` | Floating IP del WAF |
| `instances` (id, private_ip) | Mantenere con gli ID Nova |
| `logs_bucket`, `backup_vault`, `alerts_topic`, `alerts_queue_url` | Eliminare |
| `ssm_siem_tunnel` | Sostituire con il comando SSH di port forwarding: `ssh -J <utente>@<waf_ip> -L 8443:10.20.2.11:443 <utente>@10.20.2.11` |
| `account_id` | Sostituire con `project_id` OpenStack |
| `region`, `project` | Mantenere |
| `ansible_bootstrap` | Mantenere |
| **Nuovo** `ansible_inventory` | Host, IP privati, jump host: serve a generare l'inventory (sez. 3) |

#### `terraform.tfvars.json.example`

Riscrivere con le nuove variabili (rete esterna, immagine, flavor, chiave SSH, CIDR). Nessuna credenziale nel file: le credenziali vanno in `clouds.yaml` o nelle variabili `OS_*`, escluse da Git.

### 2.3 Backend dello state

Ordine di preferenza, in base a cosa offre il cluster:

1. **Swift con API S3** → backend `s3` con `endpoints.s3`, `skip_credentials_validation`, `skip_region_validation`, `skip_requesting_account_id`, `use_path_style = true`. Verificare il supporto del lock (`use_lockfile`).
2. **Backend `http` di GitLab** o di un altro servizio con locking, se disponibile.
3. **State locale** in una cartella `private/` esclusa da Git, con un solo operatore che esegue `apply`. Accettabile per un lab, ma da documentare come limite.

Il provider OpenStack non offre un backend Swift nativo nelle versioni recenti di Terraform (il backend `swift` è stato rimosso): non pianificare su quello.

### 2.4 Backup

Il backup AWS (quattro esecuzioni al giorno, 7 giorni, RPO 12 h) non ha un equivalente gestito. Opzioni:

- **Nessun backup**, ricostruzione completa da Terraform + Ansible (i dati di Juice Shop sono ricreabili). Da documentare con RTO misurato.
- **Snapshot del volume SIEM** via script (`openstack volume snapshot create`) prima delle sessioni Red/Blue, per conservare gli alert come evidenza.

Aggiornare `DR_E_RETENTION.md` di conseguenza.

---

## 3. Accesso alle VM e orchestrazione (cambiamento principale)

Su AWS tutta l'orchestrazione passa da **SSM Run Command**: `ops.py` invia script con `send()` e li attende con `wait()`/`poll()`, `configure.py` spedisce un bundle compresso con playbook e script ed esegue Ansible in locale su ogni EC2. Su OpenStack SSM non esiste.

### 3.1 Nuovo modello

- Accesso **SSH con chiave**, nessuna password.
- **Jump host**: il WAF (unico con floating IP) oppure una VM bastion dedicata. Il bastion separato è più pulito (il WAF resta solo un reverse proxy) ma consuma un floating IP e quota in più.
- Ansible gira **dal controller** (PC dell'operatore o runner CI) verso le tre VM, con `ProxyJump`.

### 3.2 File nuovi

- `ansible/ansible.cfg`: `host_key_checking`, `pipelining = True`, `ssh_args` con `ProxyJump`.
- `ansible/inventory.yml.j2` (o script che lo genera dagli output Terraform):

```yaml
all:
  vars:
    ansible_user: ubuntu
    ansible_ssh_common_args: "-o ProxyJump=ubuntu@{{ waf_ip }}"
  children:
    waf:  { hosts: { waf:  { ansible_host: 10.20.1.10 } } }
    web:  { hosts: { web:  { ansible_host: 10.20.2.10 } } }
    siem: { hosts: { siem: { ansible_host: 10.20.2.11 } } }
```

Il WAF va raggiunto direttamente (senza `ProxyJump`): sovrascrivere `ansible_ssh_common_args` sul suo host.

### 3.3 `ansible/site.yml`

- Oggi: un solo play su `hosts: localhost` che sceglie i task con `node_role` letto da `vars.json`. Cambiare in **tre play** (`hosts: siem`, `hosts: web`, `hosts: waf`) oppure mantenere un play su `all` con `when: inventory_hostname == ...`. I tre play separati sono più leggibili.
- Gli script (`waf.sh`, `agent.sh`, `web-egress.sh`, `patch_wazuh_readonly.sh`, `wazuh_retention.py`) oggi arrivano dentro il bundle SSM: copiarli sui nodi con `ansible.builtin.copy` o `script`.
- Le variabili di bootstrap (`WAZUH_VERSION`, `WAZUH_INSTALLER_SHA256`, IP, immagini) passano come `--extra-vars` o `group_vars`.
- Il task `Install the AWS HTTPS health monitor` → eliminare o sostituire (sez. 4.3).
- Rinominare i task con "AWS" nel nome (`Configure AWS WAF...`, `Install the AWS base rule...`, `...existing AWS helper`): sono solo etichette, la logica non cambia.
- Il controllo iniziale `cloud-init status --wait` (oggi nel payload di `configure.py`) va riportato come primo task: `ansible.builtin.command: cloud-init status --wait`.
- Aggiungere `ansible.builtin.wait_for_connection` all'inizio di ogni play.

---

## 4. Script di bootstrap (`project/scripts/`)

| Script | Riferimenti AWS | Azione |
|---|---|---|
| `common.sh` | Scarica e configura **amazon-cloudwatch-agent** (metriche memoria/disco, `${aws:InstanceId}`, `-m ec2`) | Togliere tutta la parte CloudWatch; tenere il resto |
| `waf-health.sh` | `boto3.client('cloudwatch').put_metric_data` per la metrica `HTTPSAvailable` | Riscrivere: stesso controllo `curl`, ma l'esito va su syslog/journald (letto da Wazuh) invece che su CloudWatch |
| `waf.sh` | Usa `WAF_PUBLIC` per il SAN del certificato | Invariato: `WAF_PUBLIC` diventa il floating IP |
| `web.sh`, `web-egress.sh` | Nessuno | Invariati |
| `siem.sh` | Nessuno | Invariato |
| `agent.sh` | Nessuno | Invariato |
| `wazuh_retention.py` | Nessuno | Invariato |

### 4.3 Monitoraggio senza CloudWatch

I 14 allarmi CloudWatch (CPU, status check, memoria, disco, HTTPS, backup) spariscono. Copertura minima proposta:

- Disco, memoria, servizi: moduli Wazuh già presenti (syscheck, rootcheck, `command` monitoring) con regole di alert.
- Disponibilità HTTPS: `waf-health.sh` rivisto che scrive su syslog + regola Wazuh se il controllo fallisce N volte.
- Opzionale: Prometheus + node_exporter, se c'è tempo.

### 4.4 Flow Logs

Nessun equivalente standard in Neutron. Alternative: Suricata sul WAF (è tra le estensioni opzionali della specifica) con log verso Wazuh, oppure documentare la mancanza.

---

## 5. Accesso Blue Team

Su AWS: utenti IAM `blue-team` e `blue-verifica` con MFA, sessione SSM `BlueDefence` con log su CloudWatch, tunnel SSM per la dashboard Wazuh, utente Wazuh in sola lettura.

| Elemento | OpenStack |
|---|---|
| Utenti IAM con MFA | Chiave SSH personale di ogni membro Blue sul bastion/WAF (utente Linux dedicato, `authorized_keys` gestito da Ansible) |
| Sessione SSM `BlueDefence` con shell limitata | Utente Linux con `sudo` ristretto ai comandi WAF/Wazuh necessari, oppure `ForceCommand` |
| Log delle sessioni su CloudWatch | `auditd` + log `sshd` inoltrati a Wazuh |
| Tunnel SSM verso Wazuh | `ssh -L 8443:10.20.2.11:443` tramite il jump host |
| Utente Wazuh read-only (`provision_wazuh_blue.py`, `patch_wazuh_readonly.sh`) | Riutilizzare: girano sul SIEM, non dipendono da AWS. Cambia solo il trasporto (SSH invece di SSM) |
| `lab.py blue-init` | Riscrivere su SSH/Ansible |

Aggiornare le guide `blue-verifica.md`, `guida-accesso-cyber.md`, `ACCESSO_BLUE_TEAM` e i file di variabili locali.

---

## 6. Script Python di gestione (radice v4.0)

Tutti importano da `ops.py`, che usa boto3 + SSM. Riscrivere `ops.py` come base comune e poi adattare gli altri.

| File | Cosa fa oggi | Azione |
|---|---|---|
| `ops.py` | `outputs()`, `checked_account()` via STS, `send()`/`poll()`/`wait()` via SSM | **Riscrivere**: `outputs()` resta (legge `terraform output -json`); `checked_account()` → controllo del progetto OpenStack con `openstacksdk`; `send()` → esecuzione via SSH (Paramiko/Fabric) oppure delega ad Ansible ad-hoc |
| `configure.py` | Verifica EC2 e SSM, invia il bundle Ansible via SSM | **Sostituire** con `ansible-playbook -i inventory.yml site.yml`; tenere i controlli su SHA-256 e versione Wazuh |
| `lab.py` | `start`/`stop`/`status` delle EC2, CA, `blue-init` | `start`/`stop`/`status` → `openstack server start/stop/show` (openstacksdk); `ca` e `secure_private` → invariati; `blue-init` → SSH |
| `lab.ps1` | Wrapper PowerShell di `lab.py` | Aggiornare i comandi |
| `apply_cyber.py` | Copia le regole Cyber e configura agenti via SSM | Convertire in ruolo/task Ansible (le regole e i template restano uguali) |
| `update_cyber_rules.py` | Aggiorna regole WAF/Wazuh via `send()` | Convertire in task Ansible con tag (`--tags cyber-rules`) |
| `provision_wazuh_blue.py` | Gira sul SIEM | Invariato; cambia solo come viene lanciato |
| `patch_wazuh_readonly.sh` | Gira sul SIEM | Invariato |
| `verify_aws.py` | Allarmi CloudWatch, SNS/SQS, controlli HTTPS | Tenere solo i controlli HTTPS/applicativi; togliere CloudWatch/SNS/SQS; rinominare `verify_lab.py` |
| `verify_blue_access.py` | 58 controlli di policy IAM/SSM | Riscrivere sui nuovi controlli (chiavi SSH, sudo ristretto, utente Wazuh read-only) |
| `verify_cost_protection.py` | Budget e stop automatico | Eliminare |
| `verify_recovery_points.py` | Età dei recovery point AWS Backup | Eliminare o sostituire con controllo degli snapshot Cinder, se adottati |
| `waf_tests.py` | Test CRS 200 → 403; cambia modalità WAF via SSM (`get_command_invocation`) | Tenere la logica; il cambio di modalità passa via SSH/Ansible |
| `browser_tests.py` | Playwright contro `https://<waf_ip>` | Invariato |
| `test_blue_dashboard.py` | Test browser della dashboard Wazuh tramite tunnel SSM | Cambiare il tunnel in SSH |
| `test_cyber_adapter.py`, `test_tools.py` | Unit test con boto3 mockato | Riscrivere i mock su openstacksdk/SSH, oppure eliminare i test legati a SSM |
| `requirements.txt` | boto3 | Sostituire con `openstacksdk`, `ansible-core`, eventualmente `paramiko`/`fabric`; tenere `playwright` |
| `cyber/tools/probe.py`, `check_evidence.py` | Nessuna dipendenza AWS | Invariati |

---

## 7. CI/CD (`.github/workflows/aws-lab.yml`)

Creare un workflow nuovo (es. `openstack-lab.yml`) e disattivare quello AWS quando il lab AWS viene dismesso.

| Step attuale | Azione |
|---|---|
| `Validate Terraform` su `v4.0/backend` e `v4.0/project` | Puntare a `OpenStack/v5.0/project`; `init -backend=false` funziona senza credenziali |
| `Scan the repository with Checkov` + baseline | Mantenere; rigenerare `.github/checkov.baseline` sul nuovo codice (i check OpenStack sono pochi rispetto ad AWS: aggiungere controlli manuali in revisione) |
| `Require independent deployment approval` (environment `aws-lab`) | Mantenere con un environment `openstack-lab` |
| `Validate deployment configuration` | Adattare alle nuove variabili (`OS_*`, rete esterna, flavor, CIDR) |
| `Verify the GitHub OIDC subject` + `configure-aws-credentials` | Eliminare: OpenStack non accetta OIDC di GitHub nella maggior parte dei deploy. Usare una **application credential** con scadenza in un secret dell'environment (`OS_AUTH_URL`, `OS_APPLICATION_CREDENTIAL_ID`, `OS_APPLICATION_CREDENTIAL_SECRET`) |
| `Verify the assumed AWS account` (STS) | Sostituire con `openstack token issue` / controllo del project ID |
| `Plan` / `Apply` | Invariati come logica; **runner self-hosted** se l'API non è pubblica (domanda 1) |
| `Run the approved Ansible deployment` (`configure.py`, `apply_cyber.py`) | `ansible-playbook` con la chiave SSH di deploy in un secret; il runner deve raggiungere il floating IP del WAF su 22 |

---

## 8. Documentazione da aggiornare

In `documentazione/attuale/`: creare una cartella `OpenStack/v5.0/` e non sovrascrivere la v4.0.

| Documento v4.0 | Azione |
|---|---|
| `README.md` | Nuova guida deploy OpenStack |
| `ACCENSIONE_SPEGNIMENTO.md` | Riscrivere su `openstack server start/stop` |
| `ANSIBLE.md` | Riscrivere: SSH + jump host invece di SSM |
| `CHECKOV.md` | Nuovo report sul codice OpenStack |
| `DR_E_RETENTION.md` | Riscrivere senza AWS Backup |
| `GITHUB_ACTIONS.md` | Riscrivere: application credential, runner |
| `STATE_TERRAFORM.md` | Riscrivere sul backend scelto |
| `STIMA_COSTI_AWS.md` | Nuova analisi: risorse consumate sul cluster (vCPU, RAM, disco) + confronto economico con AWS (la v4.0 è già un dato reale: 150 USD/mese per le lezioni, 250 USD/mese 24/7) e con Azure, come chiede la specifica |
| `DIFESA_LIVE.md`, `RIUSO_CYBER.md`, `CONTROLLI_OPS_WEB3.md` | Aggiornare i comandi di accesso; contenuto difensivo invariato |
| `BUG_AWS_4.0.md`, `RILASCIO_4.0.md` | Lasciare come storico |
| `cyber/` (guide Blue) | Aggiornare accessi e segnaposto |
| `AWS ACA/Gouthier/progressi.md` | Aggiungere la decisione di migrazione e il nuovo stato (richiesto da `AGENTS.md`) |
| `sfide.csv` / `DIFESE-SFIDE.md` | Rivedere le righe di tipo **IAM** (19) e **OPS** (5): alcune difese si appoggiavano a IAM/CloudWatch |

---

## 9. Cosa resta invariato

- Architettura logica: 3 VM, WAF in subnet pubblica, WEB e SIEM privati, flussi 443 → 3000 → 1514/1515.
- Juice Shop e ModSecurity/CRS fissati per digest.
- Installazione Wazuh con versione e SHA-256 revisionati.
- CA privata del lab e certificato con SAN sull'IP pubblico (`lab.py ca`).
- Regole Cyber: ModSecurity 10001, 10011–10015; Wazuh 100100, 110213–110217; template degli agenti.
- Filtro egress del container WEB (bridge dedicato).
- Test applicativi: `browser_tests.py`, la parte HTTP di `waf_tests.py`, `probe.py`, `check_evidence.py`.
- Checkov in CI e approvazione obbligatoria prima del deploy.

---

## 10. Dismissione del lab AWS

Dopo la conferma di OpenStack e il salvataggio delle evidenze del deploy 4.0:

1. Esportare le evidenze utili (alert Wazuh, screenshot, report test) in `evidence/` locale.
2. `terraform destroy` del progetto 4.0 sullo stesso state (dal workflow o in locale), con plan revisionato.
3. Svuotare e rimuovere il bucket Flow Logs e il backup vault (i recovery point bloccano la cancellazione del vault).
4. Rimuovere il bucket di state e il ruolo OIDC `aizoon-github-deploy` del `backend/`.
5. Stesse operazioni per il lab Free v3.1 in `us-east-1`, se ancora attivo.
6. Controllare il billing nei giorni successivi (NAT, IPv4 pubblici, EBS, snapshot).

---

## 11. Checklist operativa

- [ ] Risposte del docente ai punti della sez. 0
- [ ] Creata la cartella `OpenStack/v5.0` con copia di `ansible/`, `project/scripts/`, `cyber/`
- [ ] `versions.tf`, `variables.tf`, `network.tf`, `security.tf`, `compute.tf`, `outputs.tf` riscritti
- [ ] Lockfile del provider OpenStack con checksum Linux e locale
- [ ] Backend dello state scelto e configurato
- [ ] `terraform validate` e Checkov puliti
- [ ] Rimozione CloudWatch da `common.sh` e `waf-health.sh`
- [ ] Inventory e `ansible.cfg` con jump host
- [ ] `site.yml` diviso per gruppi, script copiati via Ansible
- [ ] `ops.py`, `configure.py`, `lab.py`, `apply_cyber.py`, `update_cyber_rules.py` riscritti
- [ ] Accesso Blue Team via SSH + utente Wazuh read-only
- [ ] Primo deploy: 3 VM attive, HTTPS 200 sul floating IP
- [ ] Test: `browser_tests.py`, `waf_tests.py`, marker 10001 → Wazuh, agenti Active
- [ ] Workflow `openstack-lab.yml` (validate + Checkov, poi plan/apply)
- [ ] Documentazione e `progressi.md` aggiornati
- [ ] Analisi costi OpenStack vs AWS vs Azure
- [ ] Lab AWS dismesso
