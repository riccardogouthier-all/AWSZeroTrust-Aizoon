# Deploy 4.0 con GitHub Actions

Il workflow `AWS lab` valida Terraform e Checkov nei push e nelle PR. Il deploy si avvia manualmente da `main` e passa dall'environment `aws-lab`. La modalità `plan` verifica il collegamento AWS e mostra il conteggio delle azioni Terraform. La modalità `deploy` applica il piano del run e configura i nodi con Ansible. I piani con eliminazioni o sostituzioni vengono rifiutati.

## 1. Protezione su GitHub

Il proprietario del repository apre **Settings → Environments → aws-lab**. Lascia un revisore del gruppo, **Prevent self-review** attivo e una sola regola branch esatta `main`. Disattiva **Allow administrators to bypass configured protection rules**. Il workflow verifica tutte le condizioni prima di richiedere credenziali AWS.

## 2. Bootstrap AWS

Usare le credenziali dell'account di destinazione in una sessione locale. Creare il bucket e il ruolo dall'operatore AWS, dalla cartella del codice 4.0. Il profilo attuale usa Stockholm. Conservare lo state del bootstrap in un percorso privato.

```powershell
$region = 'eu-north-1'
terraform -chdir=backend init
terraform -chdir=backend plan "-var=region=$region" `
  '-var=enable_github_actions=true' '-out=bootstrap.tfplan'
terraform -chdir=backend apply bootstrap.tfplan
terraform -chdir=backend output -raw bucket
terraform -chdir=backend output -raw github_deploy_role_arn
```

Per un provider GitHub già registrato, aggiungere `-var=github_oidc_provider_exists=true` al piano iniziale. Il ruolo `aizoon-github-deploy` ha trust su audience `sts.amazonaws.com` e subject immutabile del repository e dell'environment `aws-lab`. Il bootstrap concede accesso allo state e al lock e i permessi di lettura per pianificare la prima installazione con il solo bucket Flow Logs già presente. Per distribuire il lab, un operatore AWS deve fornire gli ARN delle policy di deployment revisionate nello stesso account tramite `github_deploy_policy_arns`. Generare la bozza da un piano locale con `terraform show -json` e `uvx iam-policy-autopilot@latest generate-policies plan.json --region eu-north-1 --pretty`. Revisionare le azioni IAM, i ruoli passabili, le risorse e i permessi SSM prima di collegarla.

## 3. Variabili dell'environment

| Variabile | Valore |
|---|---|
| `AWS_ACCOUNT_ID` | ID dell'account di destinazione |
| `AWS_REGION` | `eu-north-1` per il progetto attuale |
| `TF_BACKEND_BUCKET` | Output `bucket` del bootstrap |
| `AWS_DEPLOY_ROLE_ARN` | Output `github_deploy_role_arn` |
| `TESTER_IPV4_CIDRS` | Array JSON con i CIDR IPv4 autorizzati al WAF. `["192.0.2.1/32"]` è il valore di prova per il solo plan. |
| `CONFIGURE_WITH_ANSIBLE` | `true` per una nuova installazione |
| `ENABLE_BLUE_TEAM` | `false` per il progetto attuale, la SCP blocca i gruppi IAM |
| `WAZUH_VERSION` | `4.14.11` |
| `WAZUH_INSTALLER_SHA256` | `562387455e91b7bad06e7cb6fb21fc1cc3666c7e4dce7500c93c5286785ebf35`, calcolato dall'installer Wazuh scaricato il 3 dicembre 2026 |
| `BUDGET_MONTHLY_USD` | Opzionale, default `35`. Concordare la soglia prima del deploy |

Usare `["0.0.0.0/0"]` solo se si vuole il WAF pubblico per tutti. Il workflow usa OIDC e nessuna chiave AWS statica. La stima economica precedente usa tariffe Virginia e va aggiornata se si usa Stockholm.

## 4. Primo run

1. Pubblicare le modifiche su `main` dopo la review.
2. In **Actions → AWS lab → Run workflow**, scegliere `main` e `plan`. Un altro membro approva in `aws-lab`. Controllare il riepilogo del piano.
3. Per il deploy avviare un nuovo run scegliendo `deploy`. Dopo l'approvazione GitHub Actions genera un piano nuovo, blocca le eliminazioni, esegue l'apply e avvia Ansible.
4. Verificare SSM, HTTPS, backup e telemetria nel nuovo account. Il provisioning Blue Team resta separato.

[OIDC GitHub su AWS](https://docs.github.com/en/actions/how-tos/secure-your-work/security-harden-deployments/oidc-in-aws) · [Environment GitHub](https://docs.github.com/en/actions/how-tos/deploy/configure-and-manage-deployments/manage-environments)
