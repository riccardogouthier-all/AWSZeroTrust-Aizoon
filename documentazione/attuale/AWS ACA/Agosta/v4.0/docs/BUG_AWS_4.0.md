# Bug e criticità AWS 4.0

Revisione del codice AWS 4.0 (`AWS ACA/Agosta/v4.0`) e del workflow GitHub Actions, eseguita il 2 dicembre 2026. Revisione statica: nessuna modifica applicata e nessun test eseguito su AWS. I percorsi sono relativi alla radice del repository.


## Esito delle correzioni

| # | Esito |
|---|---|
| 1–2 | Workflow puntato alla 4.0. Checkov scansiona tutto il repository e blocca i finding nuovi, gli errori di parsing e i segreti. La baseline registra i finding esistenti per percorso, risorsa e ID. |
| 3–4 | Accesso SSM vincolato alla verifica del documento. Rimosso il ruolo IAM obsoleto; il gruppo usa i due documenti SSM, incluso `BlueDefence`. |
| 5–6 | Monitor WAF su loopback con validazione della CA e del SAN pubblico. Soglia Budget configurabile, predefinita a 35 USD. |
| 7 | Il deploy segnala il WEB su rete legacy. L'agente Wazuh può riprendere una configurazione interrotta e marca il completamento dopo il controllo del servizio. |
| 8 | Il test SQS elimina solo il messaggio sintetico. La cache Backup verifica vault, istanza e freschezza del job. |
| 9 | Profili IAM separati. Syslog limitato al prefisso del nodo, sessioni Blue limitate a WAF e SIEM, metriche nel namespace del progetto. CloudWatch IAM non restringe le dimensioni delle metriche. |
| 10 | Versioning Flow Logs, rimozione forzata disattivata e chiave WAF 0600 per l'utente nginx. CMK, restrizioni egress degli host e rinnovo CA restano interventi di hardening. Il filtro del container WEB è separato dall'egress degli host. |

Su stack già distribuiti revisionare il piano prima dell'apply. Lo user data cambia e il workflow respinge le eliminazioni, incluse la rimozione del ruolo BlueDefence obsoleto e le sostituzioni delle EC2.

## Sintesi

| # | Priorità | Area | Problema |
|---|---|---|---|
| 1 | Alta | CI/CD | Il workflow valida e distribuisce ancora la v3.1 |
| 2 | Alta | CI/CD | Checkov non blocca la pipeline sui finding |
| 3 | Alta | IAM | `BoolIfExists` sul controllo del documento SSM; il test accetta la richiesta senza la chiave |
| 4 | Media | IAM | Ruolo `BlueDefence` non assumibile: il gruppo Blue lo nega esplicitamente |
| 5 | Media | Rete / Monitoring | Restringendo `tester_ipv4_cidrs`, il controllo HTTPS del WAF fallisce |
| 6 | Media | Costi | Budget Terraform a 20 USD, il progetto opera con 35 USD |
| 7 | Media | Ansible | Policy di egress WEB saltata senza errore se il container esiste già su un'altra rete |
| 8 | Bassa | Verifiche | `verify_aws.py` riusa un job di backup vecchio e cancella messaggi SQS non suoi |
| 9 | Bassa | IAM | Un solo ruolo EC2 per WAF, WEB e SIEM |
| 10 | Bassa | Hardening | Bucket Flow Logs senza versioning e con `force_destroy`, nessuna CMK, egress aperto, certificati a 30 giorni |

## Dettaglio

### 1. Workflow fermo alla v3.1

[aws-lab.yml](../../../../../../.github/workflows/aws-lab.yml), righe 25 e 73.

Il job `validate` esegue `terraform validate` su `AWS ACA/Agosta/v3.1/backend` e `v3.1/project`. Il job `deploy` lavora in `AWS ACA/Agosta/v3.1`. La 4.0 non viene validata e un deploy da Actions installerebbe la versione precedente.

**Correzione:** puntare entrambi i job a `AWS ACA/Agosta/v4.0`.

### 2. Checkov non blocca sui finding

[aws-lab.yml](../../../../../../.github/workflows/aws-lab.yml), righe 39 e 53.

`checkov ... || test "$?" -eq 1` trasforma in successo l'uscita 1, cioè "ci sono check falliti". Lo script Python successivo interrompe la pipeline solo con `parsing_errors`. I finding vengono stampati ma il job passa sempre.

**Correzione:** fallire su `summary["failed"] > 0`, con eccezioni motivate tramite `--skip-check` o commenti `checkov:skip` nel codice.

### 3. Controllo del documento SSM aggirabile in assenza della chiave

[blue-team.tf](../../../../../../AWS%20ACA/Agosta/v4.0/project/blue-team.tf), riga 159; [verify_blue_access.py](../../../../../../AWS%20ACA/Agosta/v4.0/verify_blue_access.py), riga 47.

La policy del gruppo `BlueTeamLogs` consente `ssm:StartSession` su WAF e SIEM con `BoolIfExists` su `ssm:SessionDocumentAccessCheck`. Se la chiave manca nella richiesta, la condizione passa e la sessione non è vincolata ai documenti `WazuhDashboard` e `BlueDefence`. Si aprirebbe la shell predefinita, per cui il Terraform non configura la registrazione su CloudWatch. Il ruolo `BlueDefence` usa invece `Bool`, la forma corretta.

Il test `verify_blue_access.py` simula proprio questo caso (`document_check=None`) e si aspetta `allowed`, quindi conferma il comportamento debole invece di segnalarlo.

**Correzione:** usare `Bool` anche nella policy di gruppo. Nel test aspettarsi `False` con `document_check=None`.

### 4. Ruolo `BlueDefence` non assumibile

[blue-team.tf](../../../../../../AWS%20ACA/Agosta/v4.0/project/blue-team.tf), righe 68 e 172.

La trust policy del ruolo accetta solo l'utente `blue-team` con MFA. Lo stesso utente appartiene a `BlueTeamLogs`, la cui policy contiene `Deny sts:AssumeRole` sul ruolo. Il Deny esplicito prevale: il ruolo e la sua policy non sono mai utilizzabili. Il test lo conferma, perché si aspetta il diniego anche con MFA. La procedura in [DIFESA_LIVE.md](DIFESA_LIVE.md) usa infatti il documento `BlueDefence` direttamente dall'utente, non il ruolo.

**Correzione:** rimuovere il ruolo e la sua policy, oppure togliere il Deny se il ruolo deve restare come accesso separato. In entrambi i casi allineare test e documentazione.

### 5. Controllo HTTPS bloccato da CIDR ristretti

[waf-health.sh](../../../../../../AWS%20ACA/Agosta/v4.0/project/scripts/waf-health.sh), riga 13; [security.tf](../../../../../../AWS%20ACA/Agosta/v4.0/project/security.tf), riga 10.

Il WAF misura `HTTPSAvailable` contattando il proprio EIP. Il traffico esce dall'Internet Gateway e rientra con l'EIP come sorgente. Il security group accetta la 443 solo da `tester_ipv4_cidrs`. Con il valore di esempio `0.0.0.0/0` funziona. Con una lista di IP dei tester la richiesta viene scartata, la metrica vale 0 e l'allarme resta in ALARM.

**Correzione:** aggiungere una regola in ingresso per l'EIP del WAF (`/32`) oppure far puntare il controllo all'IP privato, mantenendo la verifica del certificato sul SAN pubblico.

### 6. Budget disallineato

[cost-protection.tf](../../../../../../AWS%20ACA/Agosta/v4.0/project/cost-protection.tf), riga 5.

`limit_amount = "20.0"`, mentre [progressi.md](../../../../../../AWS%20ACA/Gouthier/progressi.md) riporta un budget operativo di 35 USD. Un nuovo apply riporterebbe la soglia a 20 USD. Il solo NAT Gateway acceso per un mese costa circa 32 USD in us-east-1: con 20 USD lo stop scatta presto anche a EC2 ferme. La [stima AWS](STIMA_COSTI_AWS.md) propone 150 o 250 USD.

**Correzione:** rendere la soglia una variabile e impostarla con il valore deciso dal team.

### 7. Policy di egress WEB saltata senza errore

[site.yml](../../../../../../AWS%20ACA/Agosta/v4.0/ansible/site.yml), riga 147; [web.sh](../../../../../../AWS%20ACA/Agosta/v4.0/project/scripts/web.sh), riga 8.

`web.sh` crea `juice-shop` sulla rete bridge predefinita. Se Ansible trova un container su una rete diversa da `aizoon-web`, salta l'intero blocco: niente `web-egress.sh`, niente servizio systemd. La verifica successiva controlla solo immagine e stato `running`, quindi il play termina con successo e il WEB resta senza filtro egress. [CHECKOV.md](CHECKOV.md) afferma invece che il blocco WEB interrompe il deploy se il filtro non si applica.

**Correzione:** fallire con un messaggio esplicito, o migrare il container su `aizoon-web`, quando la rete non è quella gestita.

Collegato: l'agente Wazuh usa `creates: /var/ossec/etc/ossec.conf` (riga 229). Il file nasce con l'installazione del pacchetto, quindi dopo un errore successivo un nuovo passaggio salta `agent.sh`. La verifica finale `systemctl is-active wazuh-agent` rende comunque visibile il problema.

### 8. Effetti collaterali di `verify_aws.py`

[verify_aws.py](../../../../../../AWS%20ACA/Agosta/v4.0/verify_aws.py), righe 34–42.

- Se `evidence/backup-job.json` esiste da un deploy precedente, lo script non avvia un nuovo backup e descrive il vecchio job, anche di un'istanza o di un account non più esistenti.
- Lo script legge fino a 10 messaggi dalla coda degli allarmi e li cancella tutti, anche quelli di allarmi reali arrivati nel frattempo. Il test cerca il messaggio sintetico solo nella prima lettura.

**Correzione:** salvare l'ID dell'istanza nel file e ignorarlo se non coincide; cancellare solo i messaggi del test sintetico e ripetere la lettura fino al timeout.

### 9. Ruolo EC2 condiviso

[iam.tf](../../../../../../AWS%20ACA/Agosta/v4.0/project/iam.tf), riga 2.

WAF, WEB e SIEM usano lo stesso ruolo con `AmazonSSMManagedInstanceCore` e `CloudWatchAgentServerPolicy`. I permessi sono identici e già ristretti da un Deny su Parameter Store, quindi la compromissione di un host non aggiunge privilegi di un altro. Manca però la separazione: ogni host può scrivere log e metriche a nome degli altri.

**Correzione:** un ruolo per nodo con `logs:PutLogEvents` limitato ai propri log stream.

### 10. Hardening

- [storage.tf](../../../../../../AWS%20ACA/Agosta/v4.0/project/storage.tf), riga 24: bucket Flow Logs con `force_destroy = true` e senza versioning; cifratura SSE-S3, senza CMK. Nessuna CMK neanche su log di sessione, SNS e vault di backup (vedi [CHECKOV.md](CHECKOV.md)).
- [security.tf](../../../../../../AWS%20ACA/Agosta/v4.0/project/security.tf), righe 64 e 74: uscita 80/443 verso `0.0.0.0/0` per tutti gli host, compreso il WEB che ospita un'applicazione vulnerabile.
- [waf.sh](../../../../../../AWS%20ACA/Agosta/v4.0/project/scripts/waf.sh), righe 18–25: CA e certificato server durano 30 giorni senza rinnovo automatico. `server.key` ha permessi 644; non è leggibile da altri utenti solo perché la cartella `tls` è 700. Meglio 600.

## Segnalazioni verificate e non confermate

- **Regione in `ops.py`.** `ops.py` legge `AWS_DEFAULT_REGION`. In CI l'azione `configure-aws-credentials` imposta sia `AWS_REGION` sia `AWS_DEFAULT_REGION`, quindi la regione è corretta.
- **ARN di `SSM-SessionManagerRunShell`.** Il test usa `arn:aws:ssm:<regione>:<account>:document/SSM-SessionManagerRunShell`. È il formato della documentazione AWS, perché il documento appartiene all'account.
- **Controllo dell'approvazione senza token.** La chiamata `curl` alle environment GitHub (riga 80) non invia `Authorization`. Su un repository privato fallisce e blocca il deploy, quindi non è un bypass. Il vincolo effettivo resta la protezione configurata sull'environment `aws-lab`.

## Ordine consigliato

1. Workflow su v4.0 e Checkov bloccante (1, 2).
2. `Bool` sul documento SSM e test corretto (3).
3. Decisione sul ruolo `BlueDefence` (4).
4. Budget come variabile (6) e controllo HTTPS indipendente dai CIDR (5).
5. Errore esplicito sul WEB senza filtro (7), poi verifiche e hardening (8–10).
