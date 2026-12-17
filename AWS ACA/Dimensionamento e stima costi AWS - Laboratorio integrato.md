# Dimensionamento e stima costi AWS - Laboratorio integrato

Laboratorio Integrato Cloud Security & DevSecOps (aizoOn) · Team infrastruttura AWS · 17 dicembre 2026

## 1. Obiettivo e perimetro

Il documento descrive il dimensionamento delle istanze previste per il laboratorio integrato e stima i costi AWS necessari a eseguirlo fino alla chiusura del corso, il 16 gennaio 2027. Il laboratorio è un’unica installazione condivisa dai team Cloud, Red e Blue, nella region Europa (Stoccolma) `eu-north-1`, quella abilitata nell’account AWS del laboratorio, in una sola zona di disponibilità. Gli importi sono in USD, al netto delle imposte, con tariffe On-Demand.

Non sono previsti costi di licenza software. Ubuntu Server, Docker, OWASP Juice Shop, ModSecurity con OWASP Core Rule Set, Wazuh, Terraform, Ansible e Checkov sono open source. Il WAF è ModSecurity su EC2: non si usano AWS WAF né AWS Private CA. I costi sono quindi solo consumo di servizi AWS.

## 2. Dimensionamento delle istanze

| Ruolo | Istanza | vCPU | RAM | Disco (gp3) | Rete | Funzione |
| --- | --- | --- | --- | --- | --- | --- |
| WAF | t3.small | 2 | 2 GiB | 20 GiB | Subnet pubblica, IP pubblico | Reverse proxy nginx con ModSecurity e OWASP CRS, unico punto esposto (HTTPS 443) |
| WEB | t3.small | 2 | 2 GiB | 20 GiB | Subnet privata | Container Docker OWASP Juice Shop (porta 3000), raggiungibile solo dal WAF |
| SIEM | m7i-flex.large | 2 | 8 GiB | 50 GiB | Subnet privata | Wazuh (manager, indexer, dashboard), riceve i log da WAF e WEB sulle porte 1514/1515 |

Motivazioni:

- WAF e WEB: nginx e un container Node.js (Juice Shop) con traffico limitato a pochi tester. 2 vCPU e 2 GiB bastano; le istanze burstable T3 sono adatte a un carico a picchi durante le sessioni Red Team.
- SIEM: l’indexer di Wazuh richiede memoria. 8 GiB è il minimo ragionevole per lo stack completo su un solo nodo. Una prova di carico svolta sul laboratorio (80 eventi a 2 al secondo) ha dato 80 eventi su 80 ricevuti, latenza del 95° percentile di 1,58 s, circa 5 GiB di RAM libera e disco al 40%.
- Il disco da 50 GiB del SIEM ospita indici e archivi, con retention di 7 giorni per gli archivi e 30 giorni per gli indici degli alert.
- Rete: una VPC con subnet pubblica e privata, Internet Gateway, un NAT Gateway per l’uscita delle istanze private (aggiornamenti, immagini Docker, installer Wazuh) e due indirizzi IPv4 pubblici (WAF e NAT).
- Non è prevista alta affidabilità (una zona, un nodo per ruolo): per un laboratorio didattico con dati ricreabili il ripristino da backup è sufficiente e dimezza la spesa.

## 3. Ipotesi di utilizzo

| Scenario | Ore di accensione EC2 | Descrizione |
| --- | --- | --- |
| A. Solo lezioni | 15 ore | Circa 15 ore di lezione rimaste, a circa 5 ore a settimana fino al 16 gennaio; istanze spente fuori lezione |
| B. Lezioni e test | 45 ore | 15 ore di lezione più 30 ore di test e lavoro autonomo (Red Team, WAF, SIEM) |
| C. Sempre acceso (riferimento) | 730 ore | Ambiente disponibile 24 ore su 24, come costo mensile a regime |

Il periodo considerato va dal 17 dicembre 2026 al 16 gennaio 2027, circa un mese. Spegnendo le istanze si azzera il costo di calcolo, ma NAT Gateway, indirizzi IPv4, volumi, snapshot e log continuano a essere addebitati. Per questo la parte fissa è la stessa in tutti gli scenari.

## 4. Stima dei costi

| Voce | Ipotesi di calcolo | A. Solo lezioni, 15 h (USD) | B. Lezioni e test, 45 h (USD) | C. Sempre acceso, 730 h (USD) |
| --- | --- | --: | --: | --: |
| EC2 - 2 × t3.small | 2 × 0,0216 USD/ora | 0,65 | 1,94 | 31,54 |
| EC2 - m7i-flex.large (SIEM) | 0,10175 USD/ora | 1,53 | 4,58 | 74,28 |
| Volumi EBS gp3 | 90 GiB × 0,0836 USD/GiB-mese | 7,52 | 7,52 | 7,52 |
| NAT Gateway | 730 ore × 0,045 USD | 32,85 | 32,85 | 32,85 |
| IPv4 pubblici | 2 indirizzi × 730 ore × 0,005 USD | 7,30 | 7,30 | 7,30 |
| Dati NAT e traffico in uscita | 100 GB elaborati × 0,045 + 100 GB in uscita × 0,09 USD, senza sottrarre la franchigia gratuita | 13,50 | 13,50 | 13,50 |
| AWS Backup | 160 GB-mese di snapshot × 0,055 USD, snapshot ogni 6 ore con conservazione di 7 giorni | 8,80 | 8,80 | 8,80 |
| CloudWatch - metriche e allarmi | 43 metriche × 0,30 USD (in proporzione alle ore) + 16 allarmi × 0,10 USD | 1,87 | 2,40 | 14,50 |
| CloudWatch Logs | 25 GB ingestione × 0,54 + 25 GB-mese archiviazione × 0,03 USD | 14,25 | 14,25 | 14,25 |
| VPC Flow Logs su S3 | 25 GB consegnati × 0,25 + 15 GB-mese × 0,023 USD + 1 USD di richieste | 7,59 | 7,59 | 7,59 |
| Riserva operativa | Un ripristino di prova da backup e costi minori (SNS, SQS, crediti CPU T3) | 10,00 | 10,00 | 10,00 |
| **Totale stimato** |  | **105,86** | **110,74** | **222,13** |

Budget proposto, con margine su traffico, log e snapshot:

| Scenario | Totale stimato (USD) | Budget proposto (USD) |
| --- | --: | --: |
| A. Solo lezioni, periodo 17 dicembre - 16 gennaio | 105,86 | 130 |
| B. Lezioni e test, periodo 17 dicembre - 16 gennaio | 110,74 | 130 |
| C. Sempre acceso, per ogni mese | 222,13 | 250 |

## 5. Variante: SIEM con 4 vCPU

Se il carico durante le sessioni Red/Blue richiedesse più CPU sul SIEM, l’istanza m7i-flex.xlarge (4 vCPU, 16 GiB) costa 0,2035 USD/ora. Il totale diventerebbe 107,38 USD nello scenario A (+1,53), 115,32 USD nello scenario B (+4,58) e 296,41 USD al mese nello scenario C (+74,28). Per il periodo il budget di 130 USD resterebbe adeguato. Il dimensionamento base resta 2 vCPU e 8 GiB perché le prove svolte lo hanno confermato adeguato.

## 6. Come contenere i costi

- Spegnere WAF, WEB e SIEM fuori dalle lezioni: nello scenario B il calcolo costa circa 7 USD invece di 106 USD dello scenario sempre acceso.
- Il NAT Gateway è la voce fissa più alta (circa 40 USD con gli IPv4): in assenza di lezioni prolungate si può eliminarlo e ricrearlo con Terraform.
- Un allarme di budget AWS con azione di stop delle istanze evita superamenti non voluti.
- Retention breve (7 giorni) su snapshot, log e Flow Logs.
- Per un uso continuativo di più mesi, Compute Savings Plans o istanze riservate ridurrebbero il costo del calcolo, a fronte di un impegno di uno o tre anni non necessario per questo laboratorio.

## 7. Fonti, ipotesi e limiti

- Tariffe verificate sul listino ufficiale usato dall’[AWS Pricing Calculator](https://calculator.aws/) per la region Europa (Stoccolma), pubblicato il 17 dicembre 2026: EC2 Linux On-Demand t3.small 0,0216 USD/ora, m7i-flex.large 0,10175 USD/ora, m7i-flex.xlarge 0,2035 USD/ora; EBS gp3 0,0836 USD/GiB-mese; indirizzo IPv4 pubblico 0,005 USD/ora; CloudWatch Logs, ingestione 0,54 USD/GB; allarmi standard 0,10 USD/mese; S3 Standard 0,023 USD/GB-mese.
- NAT Gateway (0,045 USD/ora e 0,045 USD/GB): tariffa riportata nella pagina [Amazon VPC pricing](https://aws.amazon.com/vpc/pricing/), non presente per Stoccolma nel listino consultato.
- Voci stimate con tariffe di listino di altre region, in attesa del dettaglio per Stoccolma: AWS Backup per volumi EBS (0,055 USD/GB-mese), metriche personalizzate CloudWatch (0,30 USD/mese), archiviazione log (0,03 USD/GB-mese), trasferimento dati in uscita (0,09 USD/GB) e consegna dei Flow Logs (0,25 USD/GB). Riferimenti: [AWS Backup](https://aws.amazon.com/backup/pricing/), [CloudWatch](https://aws.amazon.com/cloudwatch/pricing/), [EC2](https://aws.amazon.com/ec2/pricing/on-demand/).
- I volumi di traffico, log e snapshot sono ipotesi di pianificazione, mantenute uguali negli scenari per lasciare margine.
