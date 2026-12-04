from datetime import datetime,timedelta,timezone
import json,socket,ssl,time,urllib.request,uuid
from ops import SESSION,ROOT,outputs,CONFIG,checked_account


def verify_alarm_delivery(cw, sqs, *, alarm_name, topic_arn, queue_url):
    alarms = cw.describe_alarms(AlarmNames=[alarm_name])["MetricAlarms"]
    if len(alarms) != 1:
        raise RuntimeError(f"Expected one metric alarm named {alarm_name}")
    alarm = alarms[0]
    if alarm["StateValue"] == "ALARM" or not alarm["ActionsEnabled"] or alarm["AlarmActions"] != [topic_arn]:
        raise RuntimeError("Alarm delivery test requires a metric alarm outside ALARM with only the lab SNS action")

    reason = f"Controlled synthetic delivery test {uuid.uuid4()}"
    cw.set_alarm_state(AlarmName=alarm_name, StateValue="ALARM", StateReason=reason)
    others = []
    deadline = time.monotonic() + 90
    try:
        while time.monotonic() < deadline:
            response = sqs.receive_message(
                QueueUrl=queue_url, MaxNumberOfMessages=10,
                WaitTimeSeconds=10, VisibilityTimeout=120,
            )
            matched = None
            for message in response.get("Messages", []):
                handle = message["ReceiptHandle"]
                try:
                    envelope = json.loads(message["Body"])
                    notification = json.loads(envelope["Message"])
                    is_test = (
                        envelope["TopicArn"] == topic_arn
                        and notification["AlarmArn"] == alarm["AlarmArn"]
                        and notification["NewStateValue"] == "ALARM"
                        and notification["NewStateReason"] == reason
                    )
                except (KeyError, TypeError, ValueError):
                    is_test = False
                if is_test and matched is None:
                    matched = handle
                else:
                    others.append(handle)
            if matched is not None:
                sqs.delete_message(QueueUrl=queue_url, ReceiptHandle=matched)
                return {"synthetic": True, "cpu_test_seen": True}
        raise TimeoutError("The synthetic alarm notification did not reach the queue")
    finally:
        for index in range(0, len(others), 10):
            response = sqs.change_message_visibility_batch(
                QueueUrl=queue_url,
                Entries=[
                    {"Id": str(offset), "ReceiptHandle": handle, "VisibilityTimeout": 0}
                    for offset, handle in enumerate(others[index:index + 10])
                ],
            )
            if response.get("Failed"):
                print("Some unrelated messages will reappear after their visibility timeout.")


def backup_job(backup, file, *, resource_arn, vault, role_arn, now):
    if file.exists():
        try:
            cached = json.loads(file.read_text(encoding="utf-8"))
            if cached.get("ResourceArn") == resource_arn and cached.get("BackupVaultName") == vault:
                job = backup.describe_backup_job(BackupJobId=cached["BackupJobId"])
                if (
                    job["ResourceArn"] == resource_arn
                    and job["BackupVaultName"] == vault
                    and job["State"] in {"CREATED", "PENDING", "RUNNING", "COMPLETED"}
                    and now - job["CreationDate"] <= timedelta(hours=12)
                ):
                    return job
        except (KeyError, ValueError, AttributeError, backup.exceptions.ResourceNotFoundException):
            pass

    request = backup.start_backup_job(
        BackupVaultName=vault, ResourceArn=resource_arn, IamRoleArn=role_arn,
        Lifecycle={"DeleteAfterDays": 1},
    )
    job_id = request["BackupJobId"]
    file.write_text(json.dumps({
        "BackupJobId": job_id, "ResourceArn": resource_arn, "BackupVaultName": vault,
    }, indent=2), encoding="utf-8")
    return backup.describe_backup_job(BackupJobId=job_id)


def main():
    account=checked_account();s=outputs(); result={}; now=datetime.now(timezone.utc)
    def save(): (ROOT/'evidence'/'aws-verification.json').write_text(json.dumps(result,indent=2,default=str),encoding='utf-8')
    result['checked_at']=now
    result['identity']=SESSION.client('sts').get_caller_identity()['Arn']
    result['plan']=SESSION.client('freetier').get_account_plan_state()
    result['plan'].pop('ResponseMetadata',None)
    result['ssm_nodes']=[{'id':x['InstanceId'],'ping':x['PingStatus']} for x in SESSION.client('ssm').describe_instance_information()['InstanceInformationList']]
    result['ec2']=[{'id':i['InstanceId'],'type':i['InstanceType'],'state':i['State']['Name'],'public_ip':i.get('PublicIpAddress'),'private_ip':i['PrivateIpAddress']} for res in SESSION.client('ec2').describe_instances(InstanceIds=[x['id'] for x in s['instances'].values()])['Reservations'] for i in res['Instances']]
    result['public_ports']={}
    for port in (443,22,3000,1514,1515,9200,55000):
     try:
      with socket.create_connection((s['waf_ip'],port),timeout=2):result['public_ports'][port]='reachable'
     except (OSError,TimeoutError):result['public_ports'][port]='not reachable'
    logs=SESSION.client('logs');result['log_streams']=logs.describe_log_streams(logGroupName=f'/{CONFIG.get("project", "aizoon-personal")}/system')['logStreams']
    cw=SESSION.client('cloudwatch');result['alarms']=[{'name':a['AlarmName'],'state':a['StateValue']} for a in cw.describe_alarms(AlarmNamePrefix=f'{CONFIG.get("project", "aizoon-personal")}-')['MetricAlarms']]
    result['custom_metrics']={}
    for role,node in s['instances'].items():
     for metric,dims in [('mem_used_percent',[{'Name':'InstanceId','Value':node['id']}]),('disk_used_percent',[{'Name':'InstanceId','Value':node['id']},{'Name':'path','Value':'/'},{'Name':'fstype','Value':'ext4'}])]:
      d=cw.get_metric_statistics(Namespace='AizoonLab',MetricName=metric,Dimensions=dims,StartTime=now-timedelta(minutes=25),EndTime=now,Period=60,Statistics=['Average'])['Datapoints'];result['custom_metrics'][role+'_'+metric]=len(d)
    result['flow_objects']=len(SESSION.client('s3').list_objects_v2(Bucket=s['logs_bucket'],MaxKeys=50).get('Contents',[]))
    context=ssl.create_default_context(cafile=str(ROOT/'lab-ca.crt'));base='https://'+s['waf_ip'];password=uuid.uuid4().hex+'Aa!9';email='qa-'+uuid.uuid4().hex+'@example.invalid'
    def post(path,data):
     req=urllib.request.Request(base+path,json.dumps(data).encode(),{'Content-Type':'application/json'})
     with urllib.request.urlopen(req,context=context,timeout=30) as r:return r.status,json.load(r)
    status,_=post('/api/Users/',{'email':email,'password':password,'passwordRepeat':password})
    login,data=post('/rest/user/login',{'email':email,'password':password})
    result['functional_api']={'registration':status,'login':login,'token_returned':bool(data.get('authentication',{}).get('token')),'synthetic_email':email}
    assert status==201 and login==200 and result['functional_api']['token_returned']
    result["alarm_delivery"] = verify_alarm_delivery(
        cw, SESSION.client("sqs"), alarm_name=f"{s['project']}-web-cpu",
        topic_arn=s["alerts_topic"], queue_url=s["alerts_queue_url"],
    )
    resource_arn = f"arn:aws:ec2:{s['region']}:{account}:instance/{s['instances']['web']['id']}"
    role_name = CONFIG.get("backup_role_name", "aizoon-personal-backup")
    result["backup"] = backup_job(
        SESSION.client("backup"), ROOT / "evidence/backup-job.json",
        resource_arn=resource_arn, vault=s["backup_vault"], role_arn=f"arn:aws:iam::{account}:role/{role_name}", now=now,
    )
    result["backup"].pop("ResponseMetadata", None)
    save()
    print(json.dumps(result, indent=2, default=str))


if __name__ == "__main__":
    main()
