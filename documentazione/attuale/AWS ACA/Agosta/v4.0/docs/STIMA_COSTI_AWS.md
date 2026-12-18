# Stima AWS del laboratorio ACA–CYS

**Budget proposto per le lezioni — 80 USD al mese** per 120 ore di attività, equivalenti a 15 giornate da 8 ore. Con 60 ore mensili bastano circa **70 USD** a traffico contenuto. Stoccolma (`eu-north-1`), 18 dicembre 2026. Importi in USD prima di imposte e crediti promozionali.

## Costi mensili

Un solo ambiente per gli otto partecipanti. Le ore indicano il tempo di accensione simultanea di WAF, WEB e SIEM. Il mese di riferimento ha 31 giorni.

| Voce e ipotesi | 60 ore | 120 ore | 744 ore (24/7) |
|---|---:|---:|---:|
| EC2 Linux On-Demand · 2 × t3.small a 0,0216 e 1 × m7i-flex.large a 0,10175 USD/h | 8,70 | 17,39 | 107,84 |
| NAT Gateway · 744 h × 0,046 USD | 34,22 | 34,22 | 34,22 |
| Due IPv4 pubblici · 2 × 744 h × 0,005 USD | 7,44 | 7,44 | 7,44 |
| EBS gp3 · 20 + 20 + 50 GiB a 0,0836 USD/GB-mese | 7,52 | 7,52 | 7,52 |
| AWS Backup · 90 GB-mese di snapshot a 0,0475 USD | 4,28 | 4,28 | 4,28 |
| Dati NAT · 15 / 20 / 65 GB a 0,046 USD | 0,69 | 0,92 | 2,99 |
| CloudWatch, allarmi e log · stanziamento | 3,00 | 4,00 | 12,00 |
| S3, Flow Logs, notifiche e traffico residuo · stanziamento | 1,00 | 1,00 | 2,00 |
| **Stima su valori non arrotondati** | **66,85** | **76,78** | **178,30** |
| **Budget mensile arrotondato** | **70** | **80** | **180** |
| **Budget per 3 mesi** | **210** | **240** | **540** |
| **Budget per 6 mesi** | **420** | **480** | **1.080** |

## Ipotesi operative

Spegnere le tre EC2 a fine lezione. NAT, due IPv4 e dischi continuano a costare **49,19 USD al mese** anche a EC2 spente. Con gli snapshot stimati si arriva a circa **53,46 USD**. Il WAF usa ModSecurity su EC2 e una CA locale. Il piano AWS Backup esegue quattro copie al giorno con conservazione di sette giorni.

Cost Explorer, dal 10 al 17 dicembre inclusi, registra 172,7 ore di SIEM, 345,4 ore complessive di WAF e WEB, 14,6 GB elaborati dal NAT e 0,018 GB di log acquisiti nel conto. I dati EBS equivalgono a circa 85 GB medi di snapshot nelle 178 ore di presenza del NAT. La previsione assume attività didattica leggera e franchigie ordinarie disponibili per monitoraggio e traffico. Prove intensive, restore e picchi di log possono superare il margine.

Tariffe regionali verificate con [AWS Price List](https://docs.aws.amazon.com/awsaccountbilling/latest/aboutv2/using-price-list-query-api.html) e consumi lordi da [Cost Explorer](https://aws.amazon.com/aws-cost-management/aws-cost-explorer/). Riferimenti per [VPC e IPv4](https://aws.amazon.com/vpc/pricing/), [EBS](https://aws.amazon.com/ebs/pricing/), [CloudWatch](https://aws.amazon.com/cloudwatch/pricing/) e [AWS Backup](https://aws.amazon.com/backup/pricing/).
