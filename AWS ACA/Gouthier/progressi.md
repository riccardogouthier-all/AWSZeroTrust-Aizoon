# Progressi progetto — Laboratorio AWS 4.0

**Perimetro:** versione 4.0 (`AWS ACA/Agosta/v4.0`) e contributi Cyber integrati (`Cyber CYS/Defence/Finocchielli`) · **Stato al:** 18 dicembre 2026 · **Redatto da:** coordinamento progetto

## 1. Sintesi

Il laboratorio Free 3.1 è in servizio sull'account personale con WAF in `DetectionOnly`. La 4.0 raccoglie le modifiche preparate per il nuovo lab. Sono stati verificati backup e restore, bootstrap Ansible su tre EC2 nuove, TLS con CA del lab, accesso Wazuh in sola lettura e migrazione dello state su S3. Il nuovo account ripartirà da Terraform e Ansible con dati vuoti. Restano il collaudo dalla rete della scuola, la correzione del monitor HTTPS, il test di restore nel nuovo account. GitHub Actions 4.0 è configurato con ambiente protetto e ruolo AWS OIDC. Il deploy del nuovo lab è completato. Verificati i tre nodi EC2, Ansible e i tre backup manuali cifrati. Il nuovo progetto AWS consente le API EC2 e SSM in Stockholm, `eu-north-1`. La creazione dei gruppi IAM è bloccata dalla SCP. Il workflow può avviare il lab con Blue Team rinviato. Le correzioni alla revisione del 2 dicembre sono descritte in [BUG_AWS_4.0.md](../../documentazione/attuale/AWS%20ACA/Agosta/v4.0/docs/BUG_AWS_4.0.md).

[Documentazione 4.0](../../documentazione/attuale/AWS%20ACA/Agosta/v4.0/README.md) e [rapporto di rilascio](../../documentazione/attuale/AWS%20ACA/Agosta/v4.0/docs/RILASCIO_4.0.md).

Il 4 dicembre sono stati verificati i vincoli GitHub di `aws-lab` e creati in `eu-north-1` il bucket di state e il ruolo OIDC `aizoon-github-deploy`. Il ruolo ha la policy `terraform-state-only` e i permessi di lettura per il primo `plan`. La bozza di policy di deploy resta senza allegato. Il bucket Flow Logs è privato, versionato e predisposto per la retention di sette giorni. La VPC e la consegna dei Flow Logs restano al deploy del lab.

Il primo run di plan su GitHub ha superato l’approvazione e assunto il ruolo OIDC. Il runner Linux si è fermato sul checksum del provider AWS nel lockfile. La correzione aggiunge il checksum Linux senza cambiare versione e verifica direttamente l’account via STS. Il [nuovo run plan](https://github.com/riccardogouthier-all/AWSZeroTrust-Aizoon/actions/runs/47234428806) è terminato con successo. Il piano locale sullo stesso state prevedeva 82 creazioni e nessuna eliminazione. In quella fase le EC2 del nuovo lab erano ancora da creare.

Il 10 dicembre sono stati creati i ruoli e i profili di servizio, i gruppi di log e il budget di base nello state remoto. Il ruolo OIDC ha ricevuto i permessi di deploy per il lab. SSM Run Command è limitato alle EC2 con tag del progetto. Il preflight prevede 60 creazioni e nessuna eliminazione. Il [deploy 4.0](https://github.com/riccardogouthier-all/AWSZeroTrust-Aizoon/actions/runs/48561311325) è stato avviato su `main` con approvazione di un secondo revisore su `aws-lab`. Il piano limita l’accesso al WAF all’IPv4 pubblico rilevato dalla rete della scuola. Utenti IAM Blue Team rinviati per la SCP del piano Free.

Il primo apply ha creato WAF, WEB e SIEM. Tutte e tre le EC2 sono online in SSM. L’apply si è fermato sui permessi per i tag del security group predefinito e dell’azione Budget e per la creazione del vault AWS Backup. Ansible è stato saltato. Aggiunta al ruolo OIDC la policy `deploy-reconcile-scoped`, limitata al security group del lab, all’azione del budget del progetto e ad AWS Backup su `eu-north-1` con la chiave gestita `alias/aws/backup`. Corretto lo state del security group predefinito dopo aver verificato che esiste nella VPC del lab e che nessuna interfaccia lo usa. Il [nuovo run](https://github.com/riccardogouthier-all/AWSZeroTrust-Aizoon/actions/runs/48565274682) ha ricevuto una nuova approvazione. Il piano di ripresa prevedeva cinque creazioni e un aggiornamento, senza sostituire le EC2.

**Verifica post-deploy.** Il run 48565274682 ha completato Terraform, Ansible e i controlli post-deploy. EC2 WAF, WEB e SIEM `running`, check EC2/EBS `ok`, SSM `Online`. Wazuh 4.14.11: manager, indexer, dashboard e Filebeat attivi, dashboard locale HTTP 200, agenti WEB e WAF connessi. Confermato HTTP 200 da WAF verso WEB e HTTPS 200 sul binding privato del WAF, con verifica TLS tramite CA del lab. Il monitor HTTPS usa ancora `127.0.0.1:443`, mentre la configurazione Cyber pubblica la porta sulla sola interfaccia privata del WAF. L’allarme HTTPS risulta quindi in `ALARM`. Il test esterno va ripetuto dalla rete con IPv4 presente nella allowlist. Il security group predefinito conserva le regole AWS e non è associato a interfacce di rete. AWS Backup include le tre EC2, quattro esecuzioni giornaliere e retention di sette giorni. I backup on-demand di verifica usano retention di un giorno. WAF, WEB e SIEM hanno recovery point cifrati in stato COMPLETED. WAF e WEB completati alle 15:49 CET, SIEM alle 16:09 CET. Resta da collaudare un restore nel nuovo account.

**18 dicembre 2026.** Riavviate le tre EC2 in Stoccolma. Check EC2 superati, WEB e WAF raggiungibili internamente, dashboard Wazuh HTTP 200 e due agenti attivi. Backup pianificati delle 09:00 CET completati su tutti i nodi. La soglia AWS Budgets di 35 USD risulta superata e lo stop automatico già eseguito. La stima economica aggiornata è distinta dalla soglia configurata.

## 2. Architettura

| Risorsa | Configurazione |
|---|---|
| Rete | us-east-1 per il lab Free, `eu-north-1` (Stockholm) per il nuovo lab 4.0; una AZ, VPC 10.20/16; subnet pubblica 10.20.1/24 e privata 10.20.2/24; IGW, NAT, endpoint S3 |
| WAF | t3.small, 20 GiB, 10.20.1.10 + EIP; nginx/ModSecurity/CRS, HTTPS pubblico, `DetectionOnly`; container `aizoon-waf` |
| WEB | t3.small, 20 GiB, 10.20.2.10; Juice Shop:3000 da digest Terraform; nessun IP pubblico |
| SIEM | m7i-flex.large (2 vCPU/8 GiB/50 GiB), 10.20.2.11; Wazuh 4.14.11 sulle nuove installazioni (4.14.10 sul lab Free in servizio); nessun IP pubblico |
| Gestione | SSM, SSH chiuso, IMDSv2, EBS cifrati, ruoli EC2/Backup dedicati |
| Telemetria | 14 allarmi, metriche memoria/disco/HTTPS, syslog CloudWatch, Flow Logs su S3, SNS→SQS |
| Backup | Tre EC2, ogni sei ore (02:00, 08:00, 14:00, 20:00 UTC), conservazione sette giorni, RPO 12 ore, allarme `backup-jobs` |
| Retention | 7 giorni per recovery point, log CloudWatch, Flow Logs e archivi ruotati Wazuh; 30 giorni per gli indici degli alert (ISM) |
| State | Bucket S3 cifrato e versionato con lock nativo (`backend/`) |
| Costi | Budget 35 USD/mese sul lab Free: al riavvio del 25 novembre la soglia era superata e lo stop già eseguito. Per il nuovo account stima di 80 USD/mese per 120 ore di lezione e 180 USD/mese 24/7 ([stima](../../documentazione/attuale/AWS%20ACA/Agosta/v4.0/docs/STIMA_COSTI_AWS.md)). |

Flussi: Internet→WAF:443; WAF→WEB:3000; WAF/WEB→SIEM:1514/1515; uscita 80/443. TLS con CA privata e SAN IP. Juice Shop è intenzionalmente vulnerabile: nessun dato reale.

**Configurazione.** Il controller invia il playbook Ansible via SSM Run Command; Ansible gira localmente sulle EC2. WEB: installa Docker. Per una nuova istanza, Ansible crea il container dal digest su un bridge dedicato con egress bloccato. Un container preesistente è accettato se usa la rete gestita. WAF: bootstrap, monitor HTTPS, CA privata. SIEM: controlli su installazioni parziali e checksum dell'installer, utente Blue Team, regola padre 100100. Un nuovo stack usa il profilo Ansible; su uno stack esistente mantenere il profilo in uso e revisionare il piano per eventuali sostituzioni.

**Difese Cyber integrate.** `apply_cyber.py` distribuisce senza reinstallare Wazuh la regola ModSecurity 10001 (sonda), le regole 10011–10015, l'audit JSON AHZ inoltrato come syslog `bt_waf_audit`, i template degli agenti e le classificazioni Wazuh 110213–110217. La matrice `sfide.csv` associa una difesa a ciascuna delle 118 sfide Juice Shop v20.4.0 (44 WEB, 19 IAM, 15 BUILD, 13 CRS, 8 con regole dedicate, 5 UI, 5 OPS, 5 PUB, 3 WEB3; 18 disabilitate in Docker). Il profilo Ansible per VM dedicate di Finocchielli non si usa sul lab: non eseguire `site.yml`.

## 3. Step eseguiti

Il 27 novembre AWS Backup è passato a quattro esecuzioni al giorno (02:00, 08:00, 14:00 e 20:00 UTC), con conservazione di sette giorni e RPO di 12 ore verificabile con `verify_recovery_points.py`. Il backup manuale del 27 novembre ha completato WAF, WEB e SIEM alle 18:12 CET. Verificati i recovery point, le AMI, la cifratura degli snapshot e i servizi dopo il backup. Il controllo di età è passato per tutti e tre. L'allarme per job falliti, scaduti o abortiti è attivo sul vault del lab Free. Nel nuovo account si riparte con dati vuoti.

Il restore da AWS Backup ha ricreato i tre nodi in una VPC isolata. Verificati HTTPS con CA, proxy verso WEB, servizi e regole del SIEM, file degli alert e ricezione di una nuova sonda WAF. I job AWS sono durati circa 77 secondi ciascuno, prima della configurazione di accesso e delle verifiche applicative.

Sul SIEM attivo (2 vCPU / 8 GiB), il campione leggero ha mostrato 4.834 MiB di RAM disponibile, 47% di disco usato e iowait 0–1%. Cinque sonde sono arrivate agli alert in 0,394–1,448 s. Il dato descrive un carico leggero e non dimostra la capacità durante una sessione Cyber. Rinviare il passaggio a 4 vCPU al confronto sotto carico rappresentativo.

TLS verificato con la CA del lab, IP SAN corrispondente e scadenza del certificato server al 13 dicembre 2026 UTC. Chromium, Firefox e WebKit hanno superato i test desktop e mobile con la CA attendibile e senza bypass.

State del lab Free migrato su S3 con cifratura, versioning e lock nativo. Le 70 risorse e tutti gli output coincidono con la copia privata pre-migrazione. Terraform ha assegnato una nuova lineage al backend. Il collaudo dell'approvazione GitHub è sospeso fino alla disponibilità del repository.

Il ramo `codex/dr-lab` ha superato Terraform Validate e la scansione Checkov nel [run GitHub Actions](https://github.com/riccardogouthier-all/AWSZeroTrust-Aizoon/actions/runs/46036325347). La revisione del 2 dicembre rileva però che il workflow valida ancora la v3.1 e che Checkov non fa fallire il job sui finding (bug 1 e 2): l'esito del run non vale per la 4.0. Nel lab Free il profilo EC2 nega le letture di Parameter Store. Verificati diniego e comandi SSM su tutti e tre i nodi.

L'installer ufficiale Wazuh 4.14 ora seleziona la 4.14.11. Il bootstrap richiede versione e SHA-256 revisionati. Sulle tre EC2 private nuove sono passati bootstrap, adattatore Cyber e verifica Ansible. Il test browser Blue Team su 4.14.11 ha aperto e ricaricato WEB senza richieste di scrittura sulle viste. La correzione è idempotente insieme alla configurazione della retention. Il SIEM in servizio resta sulla 4.14.10.

Provati 80 marker innocui a due richieste al secondo sul SIEM di prova. Ricevuti 80/80, p95 1,578 s, CPU mediana 3,5%, iowait massimo 3%, 5.099 MiB disponibili e disco al 40%. Manteniamo 2 vCPU/8 GiB per il carico misurato. L'account Free ha rifiutato `c7i-flex.xlarge`. Il confronto diretto a 4 vCPU resta da ripetere se il carico effettivo lo richiede.

| Data | Step | Esito |
|---|---|---|
| 13 nov | Deploy v3.1 sull'account personale: Terraform, cloud-init, ruoli IAM dedicati, budget, switch EC2, adattatore Cyber | Verificato (tre nodi SSM Online, Wazuh con quattro servizi attivi) |
| 13 nov | Verifiche: API WEB, browser Chromium/Firefox/WebKit desktop e mobile (sei pass), WAF 200 → 403 → ritorno a `DetectionOnly`, 13 allarmi OK, backup WEB COMPLETED, 34 simulazioni IAM Blue | Passate |
| 13 nov | Correlazione Cyber: marker `bt-fa7b0130b448488ba8ec286656026451`, stesso transaction ID su WAF e manager; due agenti Active, login Wazuh readonly e Threat Hunting | Verificata |
| 17 nov | Matrice di 118 difese per sfida (`sfide.csv`, `DIFESE-SFIDE.md`); catalogo confrontato con il digest di progetto; dieci test su dieci | Fatto |
| 19 nov | Integrazione delle difese Cyber sul lab; classificazione audit WAF in Wazuh; correlazione ModSecurity 10011 → Wazuh 110213 | Verificata; restano le altre classificazioni |
| 19 nov | Ansible integrato in v3.1: verifica via SSM sulle tre EC2 esistenti, play WEB `changed=0 failed=0`; Terraform `fmt`/`validate` passati | Fatto |
| 19 nov | Checkov 3.4.6: Terraform 176 pass / 18 finding, Ansible 4 pass / 5 finding, Ansible Cyber 7 / 3 | Eseguito, finding da rivedere |
| 19 nov | Accesso Blue Team: login AWS CLI con MFA confermato in CloudTrail; corretto il controllo IAM SSM e il tunnel Wazuh | Fatto; pagina Wazuh poi verificata il 25 nov con `blue-team` e `blue-verifica` |
| 19 nov | Tre EC2 verificate operative, poi fermate; budget a 35 USD con stop automatico riarmato | Fatto sul lab Free. Il Terraform 4.0 ora usa la variabile `BUDGET_MONTHLY_USD`, predefinita a 35 USD (bug 6 corretto il 3 dic) |
| 19 nov | Documentazione centralizzata (`attuale/`, `old/`) | Fatto; il 25 nov `old/` è stato rimosso e la cartella rinominata `documentazione/` |
| 25 nov | Riavvio WAF, WEB e SIEM | Tre EC2 `running` e online in SSM, homepage HTTPS 200 |
| 25 nov | Un account operativo `blue-team` con MFA e profilo di verifica separato `blue-verifica` con gli stessi permessi | 58 verifiche di policy superate. Il 3 dic la policy è passata a `Bool` sul documento SSM e il ruolo `BlueDefence` obsoleto è stato rimosso dal codice (bug 3 e 4); correzioni non ancora collaudate a runtime |
| 25 nov | Bash predefinito nel documento SSM `BlueDefence` v2 | Avvio e log CloudWatch verificati su WAF e SIEM con l'account amministrativo, Backspace e Canc verificati sul WAF |
| 25 nov | Wazuh 4.14.10, inizializzate 18 viste, impostato `checks.fields: false` e applicato `patch_wazuh_readonly.sh` | Apertura e refresh di WEB verificati con `blue-team` e `blue-verifica` in sola lettura |
| 25 nov | Commit `fd83348` "completa gli accessi Blue Team": modifiche a `lab.py`, `blue-team.tf`, `provision_wazuh_blue.py`, `verify_blue_access.py`, nuovo `patch_wazuh_readonly.sh`; aggiornati README v3.1, `DIFESA_LIVE.md` e `ACCESSO_BLUE_TEAM_v3.1.md` | Fatto; la modifica Terraform di `blue-team.tf` va applicata solo dopo plan revisionato |
| 25 nov | Riassunto dell'archivio storico `old` (piano iniziale, Learner Lab 2.0, tentativo 2, v3) in `riassunto-documentazione-old.md` | Fatto; l'archivio `old` è stato poi rimosso dal repository (commit `7caee78`), il riassunto ne conserva la sintesi |
| 25 nov | Guide di accesso Blue Team filtrate: `blue-verifica.md` e `guida-accesso-cyber.md` con segnaposto al posto di password, utenti, account, IP, ID istanze e impronta; i valori stanno in file `.txt` locali esclusi da Git (commit `7caee78`) | Fatto; le procedure sono pubblicabili, le variabili restano private |
| 25 nov | `ACCESSO_BLUE_TEAM_v3.1.md` filtrato come le altre guide: account, ID di WAF e SIEM, utenti, prefisso risorse e nome del referente sostituiti da segnaposto; valori in `variabili.txt` accanto al file, escluso da un nuovo `.gitignore` | Fatto (commit `6d39d79`) |
| 27 nov | Backup a quattro slot al giorno, 7 giorni, RPO 12 ore; tre job manuali `COMPLETED` alle 18:12 CET, tre AMI e tre snapshot cifrati; `verify_recovery_points.py` e allarme `backup-jobs` | Verificato sul lab Free |
| 27 nov | Restore dei tre nodi da backup in VPC isolata: HTTPS con CA, applicazione, servizi Wazuh e marker dal WAF ripristinato; risorse temporanee rimosse | Verificato |
| 27 nov | State del lab Free migrato su S3 (70 risorse e output identici alla copia privata); ruoli EC2 con diniego alle letture Parameter Store | Fatto; GitHub Actions sospeso fino alla disponibilità del repository |
| 27 nov | Bootstrap Ansible su tre EC2 nuove con Wazuh 4.14.11; adattatore Cyber; browser Blue Team in sola lettura; filtro egress del container WEB (bridge dedicato) provato su EC2 temporanea, seconda esecuzione a zero modifiche | Verificato su EC2 nuove; da ripetere nel nuovo account. Dal 3 dic il deploy segnala un WEB su rete non gestita (bug 7) |
| 27 nov | SIEM 2 vCPU/8 GiB a 2 marker al secondo: 80/80 ricevuti, p95 1,58 s, RAM disponibile circa 5 GiB, disco 40%, iowait massimo 3% | Dimensionamento mantenuto; `c7i-flex.xlarge` rifiutata dal piano Free |
| 27 nov | Checkov 3.4.6 su tutto il repository: Terraform 808 pass / 85 finding, Ansible 34 / 15, workflow 60 / 0; solo la 4.0: Terraform 198 / 24, Ansible 4 / 6; zero segreti | Eseguito in locale. Dal 3 dic il workflow GitHub blocca i finding nuovi rispetto a `.github/checkov.baseline` (bug 2). Finding in [CHECKOV.md](../../documentazione/attuale/AWS%20ACA/Agosta/v4.0/docs/CHECKOV.md) |
| 27 nov | Pubblicato il lab 4.0 (`AWS ACA/Agosta/v4.0`) con documentazione in `documentazione/attuale/`: DR e retention, state Terraform, controlli OPS/WEB3, stima costi, rapporto di rilascio (commit `d503886`, `9d71228`, `8451691`) | Pubblicato; i problemi della revisione del 2 dic sono stati corretti nel codice il 3 dic (righe seguenti) |
| 30 nov | `.gitignore` aggiornati per i file delle variabili (commit `e1ee72b`); ricreati in locale i tre file di variabili del lab v3.1 | Fatto; per la 4.0 mancano ancora i valori del nuovo deploy |
| 2 dic | Revisione del codice AWS 4.0 e del workflow: dieci problemi in [Bug e criticità AWS 4.0](../../documentazione/attuale/AWS%20ACA/Agosta/v4.0/docs/BUG_AWS_4.0.md) (workflow su v3.1, Checkov non bloccante, `BoolIfExists` sul documento SSM, ruolo `BlueDefence` non assumibile, budget a 20 USD nel Terraform) | Registrato; correzioni applicate il 3 dic |
| 3 dic | Correzioni della revisione 4.0 (commit `9871bdf`): workflow puntato alla 4.0, Checkov bloccante con baseline, `Bool` sul documento SSM, ruolo `BlueDefence` rimosso, monitor WAF su loopback, budget come variabile (default 35 USD), profili IAM separati per nodo, versioning dei Flow Logs, chiave WAF 0600 | Corretto nel codice e validato in CI; da collaudare a runtime. Restano CMK, egress degli host e rinnovo CA |
| 4 dic | Bootstrap in `eu-north-1` (Stockholm): bucket di state e ruolo OIDC `aizoon-github-deploy` con policy `terraform-state-only` e sola lettura per il plan; environment `aws-lab` con revisore indipendente (commit `b98a6eb`, `3c944dd`) | Fatto; la policy di deploy revisionata non è ancora allegata al ruolo |
| 4 dic | Primo run `plan` da GitHub Actions ([47233190701](https://github.com/riccardogouthier-all/AWSZeroTrust-Aizoon/actions/runs/47233190701)) | Fallito sul checksum Linux del provider AWS nel lockfile, dopo approvazione e assunzione del ruolo OIDC |
| 4 dic | Checksum Linux aggiunto ai lockfile e verifica dell'account via STS (commit `75758cb`, `cbb3492`); nuovo run `plan` ([47234428806](https://github.com/riccardogouthier-all/AWSZeroTrust-Aizoon/actions/runs/47234428806)) | Riuscito: approvazione, OIDC, account e plan. Piano locale con 82 creazioni e nessuna eliminazione |
| 4 dic | Deploy (apply + Ansible) del nuovo lab da GitHub Actions | Non eseguito: i run del 4 dic contengono solo il passo di plan e in `eu-north-1` non risultano EC2 del nuovo lab |

Finestre di archiviazione grezza richiuse (`logall_json=no`), tunnel di collaudo chiusi, nessuna chiave API permanente per Blue.

Il filtro egress del container WEB è stato verificato su una EC2 temporanea. HTTPS dall'host e ingresso dal WAF hanno funzionato prima e dopo il riavvio di Docker. Il secondo passaggio Ansible ha riportato zero modifiche. Un test del pacchetto SSM verifica che lo script di rete conservi lo shebang richiesto da systemd. Il WEB attivo nel lab Free mantiene la configurazione originaria.

## 4. Punti aperti

| Punto | Titolare |
|---|---|
| Collaudo dal vivo di 10012–10015 e delle classificazioni 110214–110217 | Blue |
| Blocco WAF non attivato | Blue |
| Sessione SSM `BlueDefence` da collaudare con l'MFA dell'operatore dal proprio PC | Blue |
| Ripetere nel nuovo account il bootstrap Ansible su tre EC2 e la verifica Wazuh in sola lettura | Cloud |
| Rivedere i finding al cambio account. La scansione completa 4.0 è in [Revisione Checkov](../../documentazione/attuale/AWS%20ACA/Agosta/v4.0/docs/CHECKOV.md). | Cloud |
| Ripetere la misura SIEM durante una lezione se cresce il carico rispetto alla prova da due richieste al secondo. | Cloud |
| Primo deploy GitHub Actions. Prima associare la policy di deploy revisionata e sostituire il CIDR di prova del WAF. | Cloud |
| Collaudare a runtime le correzioni della revisione 4.0 ([elenco](../../documentazione/attuale/AWS%20ACA/Agosta/v4.0/docs/BUG_AWS_4.0.md)) | Cloud |
| Budget 35 USD superato al riavvio del 25/11 con stop già eseguito: verificare consumo e decidere soglia o azione di stop | Cloud |
| Piano FREE con scadenza rilevata il 28/11/2026, già trascorsa: verificare lo stato dell'account; budget AWS ritardato | Cloud |
| Scadenza effettiva di indici e archivi (7 e 30 giorni) da osservare nel nuovo lab | Cloud |
| Certificato server del lab in scadenza il 13 dicembre 2026 UTC, senza rinnovo automatico (30 giorni): rinnovarlo o prevedere il rinnovo | Cloud |
| Enrollment agenti protetto solo dai security group | Cloud + Blue |
| Variabili delle guide 4.0 (`blue-verifica`, `guida-accesso-cyber`, `ACCESSO_BLUE_TEAM`) da compilare con i valori del nuovo deploy | Cloud |
| Esiti applicativi delle sfide (WEB, IAM, UI, BUILD, OPS, WEB3) | Titolari indicati in `sfide.csv` |

## 5. Rischi e vincoli

- Lo state Terraform del lab Free risiede su S3 privato: non applicare uno state vuoto sul deploy esistente; un'installazione per account (`blue-team` e `BlueTeamLogs` hanno nomi fissi).
- Una modifica a `user_data` può sostituire le VM; le modifiche live non tornano da sole nell'IaC. Revisionare sempre il plan.
- L'installer Wazuh della serie 4.14 è mutabile: verificare la patch attesa e fornire il SHA-256 dell'installer prima di un nuovo deploy.
- Il marker 10001 è una sonda di integrazione, non prova la copertura di tutte le famiglie CRS. Un alert indica una corrispondenza, non un attacco bloccato.
- Una sfida è "previene" solo dopo rifiuto verificato, stato integro e controllo positivo autorizzato.
- Lo stop delle EC2 lascia costi di NAT, IPv4, EBS, log e backup; lo start è rifiutato se il budget è raggiunto. `destroy` non va usato per fermare le lezioni.
- Non eseguire `verify_aws.py` o `waf_tests.py` durante una prova Red non concordata: hanno effetti.
- Segreti e log integrali restano in `private/` e `evidence/`, esclusi da Git; si conservano solo evidenze minimizzate.
- Le guide Cyber in Git usano segnaposto: password e identificativi stanno nei file `*variabili*.txt` locali, ignorati da Git. Account e ID delle istanze sono ora filtrati anche in `ACCESSO_BLUE_TEAM_v3.1.md`, ma restano nella cronologia Git dei commit precedenti; le password mostrate durante la preparazione delle guide vanno ruotate se i log della sessione non sono privati.

## 6. Prossimi passi per team

### Team Cloud

1. Verificare lo stato del piano FREE (scadenza rilevata il 28/11, trascorsa) e il budget da 35 USD, già superato al riavvio del 25/11; per il nuovo account adottare il budget di 80/180 USD/mese.
2. Verificare nel nuovo account permessi, tipi EC2 disponibili e bootstrap da Terraform.
3. Dopo la revisione dei permessi OIDC di deploy e del CIDR WAF, approvare il primo deploy da GitHub Actions.
4. Controllare nel nuovo lab l'età dei recovery point e la scadenza degli indici Wazuh.
5. Provare il perimetro del ruolo EC2 dopo il deploy e il filtro egress del container WEB.
6. Usare la [stima AWS 4.0](../../documentazione/attuale/AWS%20ACA/Agosta/v4.0/docs/STIMA_COSTI_AWS.md) per dimensionamento e durata. Budget proposto: 80 USD/mese per 120 ore di lezione o 180 USD/mese 24/7.

### Team Cyber — Blue (difesa)

1. Collaudare sul lab le regole 10012–10015 e le classificazioni 110214–110217, con timestamp UTC, marker e transaction ID; `wazuh-analysisd -t`.
2. Collaudare la sessione SSM `BlueDefence` dal PC del membro Blue con il suo MFA.
3. Promuovere al blocco in staging solo le regole senza regressioni; rollback a `DetectionOnly` se si rompe traffico normale.
4. Autenticare l'enrollment degli agenti Wazuh.
5. Assegnare e tracciare le righe WEB/IAM/UI/BUILD ai titolari e registrare per ciascuna segnale osservato ed esito applicativo.

### Team Cyber — Red (attacco)

1. Concordare con Blue e Cloud sorgente, finestra e marker delle prove.
2. Eseguire la prova asincrona (attacco → analisi Blue → modifica → replay) e la prova sincrona, con Blue che modifica WAF/SIEM durante la finestra.
3. Dopo il blocco, ripetere gli attacchi per confermare che la sfida "previene" davvero.
4. Riportare ogni test con ora UTC, marker, regola ed esito, senza segreti.
5. Non attaccare fuori finestra.

## 7. Da aggiungere per un'architettura ridondata e sicura

Stato attuale: una sola AZ, una sola istanza per ruolo, un solo NAT, backup con conservazione di sette giorni, WAF in `DetectionOnly`. Il guasto di un nodo o della AZ ferma servizio o SIEM. Ogni modifica passa da plan revisionato.

### Ridondanza

| Priorità | Team | Intervento | Note |
|---|---|---|---|
| Alta | Cloud | Seconda AZ con subnet pubblica e privata duplicate | Elimina il guasto di AZ come punto unico. |
| Alta | Cloud | Application Load Balancer davanti a due WAF (uno per AZ) con health check; WAF non più raggiungibile direttamente | Sostituisce l'EIP singolo; certificato ACM. |
| Alta | Cloud | Due WEB, uno per AZ, dietro i WAF | Juice Shop è senza stato. |
| Alta | Cloud | Un NAT gateway per AZ con route table separate | Oggi se il NAT cade, WEB e SIEM perdono l'uscita. |
| Media | Cloud | Auto Scaling group con minimo 1 per ruolo e AMI preconfezionate | Richiede bootstrap idempotente (già in Ansible). |
| Media | Cloud + Blue | SIEM: secondo nodo (cluster Wazuh) o almeno snapshot dell'indexer su S3 con ripristino provato | Punto unico più critico per i log. |
| Media | Cloud | Backup: retention di sette giorni e restore provato su tutti i nodi | Restore provato il 27/11; copia tra regioni o account da rivalutare se sarà necessario conservare evidenze. |
| Media | Cloud + Blue | Log Flow/CloudWatch/S3 con versioning, replica e lifecycle | Retention anche per archivi e indici Wazuh. |
| Bassa | Cloud + Blue | Piano di continuità: RTO/RPO, runbook di failover, prova periodica | Definire cosa si accetta di perdere. |

### Sicurezza

| Priorità | Team | Intervento | Note |
|---|---|---|---|
| Alta | Blue | Passare il WAF da `DetectionOnly` a blocco, regola per regola, dopo staging e controllo dei falsi positivi | Rollback documentato; confermare con prova Red. |
| Alta | Cloud | MFA su tutti gli utenti IAM, nessuna chiave permanente, restringere `AdministratorAccess` del titolare | MFA Blue già confermata. |
| Alta | Blue | Enrollment agenti Wazuh con autenticazione e validazione del certificato del manager | Oggi solo security group. |
| Alta | Cloud | Certificato TLS pubblico (ACM/Let's Encrypt) o CA privata distribuita ai client; chiudere i test con bypass TLS | SAN corretti, scadenze monitorate. |
| Alta | Cloud | State Terraform su backend remoto (S3 cifrato, versioning, lock) | Fatto per il lab Free; da creare nel nuovo account (`backend/`). |
| Media | Cloud | AWS WAF o Shield davanti all'ALB per DDoS e rate limiting | Oltre a ModSecurity. |
| Media | Cloud + Blue | GuardDuty, CloudTrail multi-regione su bucket protetto, Config e Security Hub; allarmi su root, IAM e security group | Il SIEM oggi raccoglie solo log di host. |
| Media | Cloud | Segreti in Secrets Manager/SSM Parameter Store con rotazione; KMS gestito dal cliente per EBS, S3 e log | Oggi chiave di default. |
| Media | Cloud | Pipeline CI con Terraform, Checkov e deploy approvato | Workflow pronto nel ramo di lavoro. Approvazione e OIDC da verificare con i permessi del proprietario del repo. |
| Media | Cloud | Patching con SSM Patch Manager; pin Wazuh e immagini a digest | Installer 4.14 mutabile. |
| Bassa | Cloud | VPC endpoint per SSM, S3 e CloudWatch; NACL e SG minimi | Meno superficie e meno costo NAT. |
| Bassa | Cloud | Allarmi di costo e salute per ogni componente nuovo; SIEM a 4 vCPU/8 GiB | Raddoppiare i nodi raddoppia i costi: rivedere il budget da 35 USD. |

Decisioni del [rapporto DR](../../documentazione/attuale/AWS%20ACA/Agosta/v4.0/docs/DR_E_RETENTION.md): seconda AZ, ALB, nodi duplicati, NAT per AZ, ASG e SIEM in cluster sono rimandati finché non c'è un RTO concordato (il restore copre il guasto di un nodo); copie di backup tra regioni o account e replica dei log rimandate per il lab con dati ricreabili; TLS pubblico, AWS WAF gestito, Shield e servizi di audit avanzati da rivalutare se emergono requisiti.

Il team Cloud realizza gli interventi infrastrutturali; il team Blue valida regole, agenti e SIEM; Red prova l'esito. Seconda AZ, secondo NAT, ALB e nodi doppi aumentano la spesa in modo sensibile: per il laboratorio basta il livello "Alta", il resto resta progetto di riferimento.
