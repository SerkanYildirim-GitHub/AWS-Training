<p align="center"><img src="../../assets/vpc-flow-logs-banner.svg" alt="AWS Training by SRKN — Amazon VPC Flow Logs" width="850"></p>

# Amazon VPC Flow Logs
**VPC FLOW LOGS / IAM / CLOUDWATCH / AWS CLI / LOG ANALYTICS**

I enabled VPC-level network traffic logging on the infrastructure established in [Network Access Control Lists](../Lab21-Network-ACLs/Network-ACLs.md) and [NAT Gateway](../Lab22-NAT-Gateway/NAT-Gateway.md). I configured a service role for CloudWatch Logs, generated accepted and rejected traffic, and resolved an actual log-delivery authorization failure using the AWS CLI and IAM Policy Simulator.

I then analyzed live network traffic with the updated CloudWatch Log Analytics interface, quantified rejected traffic, and distinguished ordinary internet background traffic from evidence of a volumetric attack. The underlying VPC and EC2 provisioning procedures are documented in [AWS CLI — Building the AWS Networking Environment](../Lab01-AWS-CLI/AWS-CLI-LAB.md#01-building-the-aws-networking-environment) and [EC2 Bootstrapping — instance configuration](../Lab02-EC2-Bootstrapping/EC2-Bootstrapping-Lab.md).

---

## Contents

- [01 Purpose and core concepts](#01-purpose-and-core-concepts)
- [02 Architecture and configuration](#02-architecture-and-configuration)
- [03 Creating the IAM delivery role](#03-creating-the-iam-delivery-role)
- [04 Creating the VPC Flow Log](#04-creating-the-vpc-flow-log)
- [05 Generating controlled network traffic](#05-generating-controlled-network-traffic)
- [06 Troubleshooting IAM delivery authorization](#06-troubleshooting-iam-delivery-authorization)
- [07 Inspecting actual ACCEPT records](#07-inspecting-actual-accept-records)
- [08 Real-world network security analysis](#08-real-world-network-security-analysis)
- [09 Final verification and resource state](#09-final-verification-and-resource-state)
- [10 SAA-C03 review and production design](#10-saa-c03-review-and-production-design)
- [11 AWS cost estimate](#11-aws-cost-estimate)
- [12 Technical competencies and references](#12-technical-competencies-and-references)

---

## 01 Purpose and core concepts

VPC Flow Logs records IP traffic metadata associated with monitored network interfaces. It can be configured at VPC, subnet or individual ENI scope, and can deliver records to CloudWatch Logs, Amazon S3 or Amazon Data Firehose. Flow Logs is a passive, best-effort monitoring feature: it does not inspect packet payloads, block traffic or require an EC2 agent. Some traffic types (such as traffic to the Amazon-provided DNS resolver) are excluded.

| Industry use case | Purpose |
|---|---|
| Network troubleshooting | Determine which flows are accepted or rejected |
| Security operations | Analyze external probing and unusual network patterns |
| Multi-tier applications | Validate traffic between public and private tiers |
| Governance and audit | Retain network metadata according to a defined retention policy |
| Capacity analysis | Summarize packet counts and traffic volume |

| Destination | Typical use |
|---|---|
| CloudWatch Logs (selected) | Interactive investigation, queries and metrics |
| S3 | Long-term storage, Athena analysis and data lakes |
| Data Firehose | Managed streaming delivery to downstream destinations |

Flow Logs differs from CloudTrail (AWS API and account activity) and CloudWatch Agent (OS/application telemetry). It complements security groups and NACLs without enforcing them.

<p align="center"><img src="images/flow-log-scope.svg" alt="Traffic monitoring scope" width="850"></p>

*Flow Log scope determines which interfaces are monitored, while destination determines the analysis workflow.*

## 02 Architecture and configuration

I reused `SY-NACL-VPC` (`vpc-0724fd3754cd1cdc4`) in `us-east-1` with four subnets. The NAT Gateway was already deleted. The public EC2 had direct internet access; the private EC2 remained reachable through the bastion. No new EC2 instance or NAT Gateway was required.

| Resource | Configuration |
|---|---|
| VPC | SY-NACL-VPC · 10.0.0.0/16 |
| Public EC2 | SY-NACL-Test-EC2 · 10.0.0.31 · public IP 54.84.207.79 |
| Private EC2 | SY-NACL-Private-A · 10.0.2.81 · no public IP |
| Public subnet A | 10.0.0.0/24 · us-east-1a |
| Public subnet B | 10.0.1.0/24 · us-east-1b |
| Private subnet A | 10.0.2.0/24 · us-east-1a |
| Private subnet B | 10.0.3.0/24 · us-east-1b |
| Flow Log | SY-VPC-Flow-Log |
| Delivery role | SY-VPC-FlowLogs-Role |
| Inline permissions | SY-VPC-FlowLogs-CW-Policy |
| Destination | /aws/vpc-logs |

### Architecture Highlight

```mermaid
flowchart TB
    Client[Local SSH client] --> IGW[Internet Gateway]
    subgraph VPC[SY-NACL-VPC · 10.0.0.0/16]
      subgraph A[Public A · AZ a]
        PUB[Public EC2 · 10.0.0.31]
        EP[Public ENI]
        PUB --- EP
      end
      subgraph B[Private A · AZ a]
        PRI[Private EC2 · 10.0.2.81]
        EI[Private ENI]
        PRI --- EI
      end
      PUB -->|Internal SSH| PRI
      PB[Public B · AZ b]
      PRB[Private B · AZ b]
      EP -.-> FL[SY-VPC-Flow-Log · ALL]
      EI -.-> FL
    end
    IGW --> PUB
    ROLE[IAM service role] -.->|Assume role and publish| FL
    FL --> CW[CloudWatch Logs · /aws/vpc-logs]
    CW --> S1[Public ENI log stream]
    CW --> S2[Private ENI log stream]
    CW --> Q[Log Analytics · Logs Insights QL]
```

<p align="center"><img src="images/flow-architecture.svg" alt="Actual Flow Logs delivery architecture" width="850"></p>

*The monitored interfaces produce separate metadata records for CloudWatch, authorized by a dedicated service role.*

The dotted capture paths represent metadata collection, not packet forwarding. The VPC and workloads were retained for subsequent implementations; the temporary monitoring resources were later removed.

## 03 Creating the IAM delivery role

I navigated to IAM → Roles → Create role, selected Custom trust policy, and configured `SY-VPC-FlowLogs-Role`. This role is assumed by the Flow Logs service, not by an EC2 instance. I intentionally skipped managed permission selection because the CloudWatch permissions would be defined in a separate inline policy.

| Setting | Value |
|---|---|
| Role name | SY-VPC-FlowLogs-Role |
| Description | Allows VPC Flow Logs to publish network traffic records to CloudWatch Logs |
| Trusted entity | vpc-flow-logs.amazonaws.com |
| Maximum session duration | 1 hour |
| Tags | Project=SY-AWS-Training and Purpose=NetworkMonitoring (requested; two tags shown) |

The trust policy was:

```json
{
  "Version": "2012-10-17",
  "Statement": [{
    "Effect": "Allow",
    "Principal": {"Service": "vpc-flow-logs.amazonaws.com"},
    "Action": "sts:AssumeRole"
  }]
}
```

<table><tr><td align="center"><a href="images/screenshot-01.png"><img src="images/screenshot-01.png" alt="IAM role created with VPC Flow Logs trusted service." width="850"></a></td></tr></table>

<p><sub><strong>Screenshot 01:</strong> IAM role created with VPC Flow Logs trusted service.</sub></p>

<table><tr><td align="center"><a href="images/screenshot-02.png"><img src="images/screenshot-02.png" alt="Role trust policy with sts:AssumeRole and the service principal." width="850"></a></td></tr></table>

<p><sub><strong>Screenshot 02:</strong> Role trust policy with sts:AssumeRole and the service principal.</sub></p>

### 3.1 Configuring the intended permissions

I opened Permissions → Add permissions → Create inline policy and entered the following five-action CloudWatch Logs policy. The initial editor and review screens showed the correct intended configuration, but did not prove that the policy had been saved. The missing attachment was discovered and corrected later (Section 06).

```json
{
  "Version": "2012-10-17",
  "Statement": [{
    "Effect": "Allow",
    "Action": [
      "logs:CreateLogGroup",
      "logs:CreateLogStream",
      "logs:PutLogEvents",
      "logs:DescribeLogGroups",
      "logs:DescribeLogStreams"
    ],
    "Resource": "*"
  }]
}
```

| Action | Purpose |
|---|---|
| logs:CreateLogGroup | Create the named destination if needed |
| logs:CreateLogStream | Create per-interface log streams |
| logs:PutLogEvents | Deliver records to a stream |
| logs:DescribeLogGroups | Discover log groups |
| logs:DescribeLogStreams | Discover streams |

The selected name was `SY-VPC-FlowLogs-CW-Policy`. An inline policy belongs to a single identity and is not independently reusable as a managed policy.

<table><tr><td align="center"><a href="images/screenshot-03.png"><img src="images/screenshot-03.png" alt="Intended inline permissions policy in the IAM JSON editor." width="850"></a></td></tr></table>

<p><sub><strong>Screenshot 03:</strong> Intended inline permissions policy in the IAM JSON editor.</sub></p>

<table><tr><td align="center"><a href="images/screenshot-04.png"><img src="images/screenshot-04.png" alt="Review page for the CloudWatch Logs inline policy; attachment not yet verified." width="850"></a></td></tr></table>

<p><sub><strong>Screenshot 04:</strong> Review page for the CloudWatch Logs inline policy; attachment not yet verified.</sub></p>

<p align="center"><img src="images/iam-authorization.svg" alt="IAM trust and permissions" width="850"></p>

*A role must have both valid trust and effective permissions; the intended configuration is shown here.*

> [!IMPORTANT]
> The role's trust policy and permissions policy are separate. The actor configuring the flow log also needs appropriate API authorization, including `iam:PassRole` as applicable. In production, use `aws:SourceAccount` and `aws:SourceArn` conditions in the trust relationship to mitigate confused-deputy risk, and scope permissions to the intended log resources wherever supported. The five-action policy above follows AWS's documented baseline; `Resource: "*"` is not the narrowest possible scope.

## 04 Creating the VPC Flow Log

I selected the existing VPC in VPC → Your VPCs → Flow logs. Its initial inventory contained no Flow Logs.

<table><tr><td align="center"><a href="images/screenshot-05.png"><img src="images/screenshot-05.png" alt="Existing VPC and empty Flow Logs inventory." width="850"></a></td></tr></table>

<p><sub><strong>Screenshot 05:</strong> Existing VPC and empty Flow Logs inventory.</sub></p>

I opened Create flow log and configured VPC-wide capture with a one-minute maximum aggregation interval. I chose All so that both permitted and rejected flows would be observable.

| Setting | Verified value |
|---|---|
| Name | SY-VPC-Flow-Log |
| Scope | Entire SY-NACL-VPC |
| Traffic filter | All |
| Maximum aggregation interval | 1 minute |
| Destination | CloudWatch Logs |
| Log group | /aws/vpc-logs |
| Service access | Existing role: SY-VPC-FlowLogs-Role |
| Format | AWS default |
| ECS metadata | Disabled |
| EC2 tag fields | Disabled |
| Tags | Name=SY-VPC-Flow-Log; Project=SY-AWS-Training; Purpose=NetworkMonitoring |

Aggregation controls the maximum interval over which packets are summarized, not a guaranteed delivery latency. Delivery occurs asynchronously; a one-minute interval does not promise a one-minute wait for a visible log event.

<table><tr><td align="center"><a href="images/screenshot-06.png"><img src="images/screenshot-06.png" alt="Flow Log creation settings, All traffic and CloudWatch destination." width="850"></a></td></tr></table>

<p><sub><strong>Screenshot 06:</strong> Flow Log creation settings, All traffic and CloudWatch destination.</sub></p>

<table><tr><td align="center"><a href="images/screenshot-07.png"><img src="images/screenshot-07.png" alt="Existing IAM role, AWS default log format and tags." width="850"></a></td></tr></table>

<p><sub><strong>Screenshot 07:</strong> Existing IAM role, AWS default log format and tags.</sub></p>

<p align="center"><img src="images/traffic-filters.svg" alt="Traffic selection filters" width="850"></p>

*A filter selects which records to collect, not which packets are permitted.*

The AWS default record format contains 14 space-delimited fields:

```text
version account-id interface-id srcaddr dstaddr srcport dstport protocol packets bytes start end action log-status
```

| Group | Fields | Purpose |
|---|---|---|
| Resource identity | version, account-id, interface-id | Record version and network interface ownership |
| Connection | srcaddr, dstaddr, srcport, dstport, protocol | Directional network flow and protocol number |
| Volume | packets, bytes | Aggregated packet and byte count |
| Time | start, end | Unix epoch seconds for capture interval |
| Decision | action | ACCEPT or REJECT |
| Collection | log-status | OK, NODATA or SKIPDATA |

The default record is version 2. It does not identify the individual NACL or security-group rule responsible for a denial, nor does it contain packet payloads.

<p align="center"><img src="images/record-format.svg" alt="Default record structure — 14 fields" width="850"></p>

*Field order matters when parsing the raw space-delimited records.*

I created the Flow Log (`fl-073f45fa0e171c9eb`) on December 3, 2026 at 18:04:43 PST. It entered Active state; delivery success was not yet established.

<table><tr><td align="center"><a href="images/screenshot-08.png"><img src="images/screenshot-08.png" alt="Created Flow Log showing Active state and configured destination." width="850"></a></td></tr></table>

<p><sub><strong>Screenshot 08:</strong> Created Flow Log showing Active state and configured destination.</sub></p>

## 05 Generating controlled network traffic

### 5.1 Accepted SSH and HTTPS traffic

I connected to the public instance using PowerShell, verified its hostname and ran two HTTPS commands.

```powershell
ssh -o ConnectTimeout=10 -i "sy-aws-training.pem" ec2-user@54.84.207.79
```

```bash
hostname
curl -I --connect-timeout 10 https://aws.amazon.com
curl --connect-timeout 10 https://checkip.amazonaws.com
```

I observed `ip-10-0-0-31.ec2.internal`, `HTTP/2 200`, and external address `54.84.207.79`. The returned address matched the public EC2 address; it was not the deleted NAT Gateway's EIP.

<table><tr><td align="center"><a href="images/screenshot-09.png"><img src="images/screenshot-09.png" alt="Successful public EC2 SSH and HTTPS tests with personal source IP masked." width="850"></a></td></tr></table>

<p><sub><strong>Screenshot 09:</strong> Successful public EC2 SSH and HTTPS tests with personal source IP masked.</sub></p>

### 5.2 Rejected SSH traffic

To produce a controlled denial, I changed only inbound rule 200 on `SY-Public-NACL` from Allow to Deny for TCP 22 and my trusted source. The security group was not changed. The existing SSH session disconnected, and a new connection attempt timed out.

```powershell
ssh -o ConnectTimeout=10 -i "sy-aws-training.pem" ec2-user@54.84.207.79
```

<table><tr><td align="center"><a href="images/screenshot-10.png"><img src="images/screenshot-10.png" alt="Explicit Deny on public NACL rule 200." width="850"></a></td></tr></table>

<p><sub><strong>Screenshot 10:</strong> Explicit Deny on public NACL rule 200.</sub></p>

<table><tr><td align="center"><a href="images/screenshot-11.png"><img src="images/screenshot-11.png" alt="Existing SSH connection reset and new connection timed out." width="850"></a></td></tr></table>

<p><sub><strong>Screenshot 11:</strong> Existing SSH connection reset and new connection timed out.</sub></p>

I restored rule 200 to Allow. The terminal verified the controlled denial; because log delivery was failing at the time, the matching record was not independently identified later. The external REJECT records analyzed below are separate observations.

<p align="center"><img src="images/controlled-traffic.svg" alt="Controlled ACCEPT and REJECT generation" width="850"></p>

*The network test established the effect of the NACL. Log delivery was validated independently.*

## 06 Troubleshooting IAM delivery authorization

### 6.1 Symptom and diagnosis

The destination log group `/aws/vpc-logs` did not appear after traffic generation. Rather than manually creating a log group or replacing the Flow Log, I investigated its delivery status from AWS CloudShell in `us-east-1`. Resource state and delivery state are independent: the former describes the configuration resource, and the latter reports whether the service can deliver records.

```bash
aws ec2 describe-flow-logs \
  --flow-log-ids fl-073f45fa0e171c9eb \
  --region us-east-1 \
  --query 'FlowLogs[].{State:FlowLogStatus,Delivery:DeliverLogsStatus,Error:DeliverLogsErrorMessage,LogGroup:LogGroupName}' \
  --output table
```

The output reported `ACTIVE`, `FAILED`, and `Access error`. This was not simply a lack of traffic.

<table><tr><td align="center"><a href="images/screenshot-12.png"><img src="images/screenshot-12.png" alt="AWS CLI identifies Active resource and Failed log delivery with Access error." width="850"></a></td></tr></table>

<p><sub><strong>Screenshot 12:</strong> AWS CLI identifies Active resource and Failed log delivery with Access error.</sub></p>

<p align="center"><img src="images/delivery-failure.svg" alt="Active Flow Log — failed delivery" width="850"></p>

*The delivery error was diagnosed separately from the Flow Log resource state.*

### 6.2 Root cause: missing inline policy

I checked the inline policies on the role:

```bash
aws iam list-role-policies \
  --role-name SY-VPC-FlowLogs-Role
```

The reported policy list was empty. Although I had entered the correct permissions JSON earlier, the policy was not present on the role. The trust relationship was valid. Skipping managed permissions during role creation was intentional; the failure arose because the subsequent custom permissions had not been persisted. The exact reason the console save was not completed is not established.

### 6.3 Remediation using AWS CLI

I attached the intended inline policy directly without recreating the Flow Log or broadening its original permissions:

```bash
aws iam put-role-policy \
  --role-name SY-VPC-FlowLogs-Role \
  --policy-name SY-VPC-FlowLogs-CW-Policy \
  --policy-document '{
    "Version": "2012-10-17",
    "Statement": [{
      "Effect": "Allow",
      "Action": [
        "logs:CreateLogGroup",
        "logs:CreateLogStream",
        "logs:PutLogEvents",
        "logs:DescribeLogGroups",
        "logs:DescribeLogStreams"
      ],
      "Resource": "*"
    }]
  }'

aws iam list-role-policies \
  --role-name SY-VPC-FlowLogs-Role
```

The returned list contained `SY-VPC-FlowLogs-CW-Policy`, confirming that the policy was now attached.

<table><tr><td align="center"><a href="images/screenshot-13.png"><img src="images/screenshot-13.png" alt="CLI policy attachment and verification of the inline policy name." width="850"></a></td></tr></table>

<p><sub><strong>Screenshot 13:</strong> CLI policy attachment and verification of the inline policy name.</sub></p>

I repeated the delivery-status check. It still returned Failed immediately after remediation, so I did not assume operational recovery based only on the policy attachment.

<table><tr><td align="center"><a href="images/screenshot-14.png"><img src="images/screenshot-14.png" alt="Immediate post-remediation delivery check still reporting Access error." width="850"></a></td></tr></table>

<p><sub><strong>Screenshot 14:</strong> Immediate post-remediation delivery check still reporting Access error.</sub></p>

### 6.4 Evaluating permissions with IAM Policy Simulator

I evaluated all five required actions using the role ARN retrieved dynamically. The command is read-only and avoids hard-coding an account identifier.

```bash
aws iam simulate-principal-policy \
  --policy-source-arn "$(aws iam get-role \
  --role-name SY-VPC-FlowLogs-Role \
  --query 'Role.Arn' --output text)" \
  --action-names \
    logs:CreateLogGroup \
    logs:CreateLogStream \
    logs:PutLogEvents \
    logs:DescribeLogGroups \
    logs:DescribeLogStreams \
  --query 'EvaluationResults[].{Action:EvalActionName,Decision:EvalDecision}' \
  --output table
```

| IAM action | Simulator decision |
|---|---|
| logs:CreateLogGroup | allowed |
| logs:CreateLogStream | allowed |
| logs:PutLogEvents | allowed |
| logs:DescribeLogGroups | allowed |
| logs:DescribeLogStreams | allowed |

The simulation validated the identity-based decisions for the requested actions. It did not prove the service had actually assumed the role, or that all live authorization conditions, resource policies or organization restrictions were satisfied. Live delivery remained the decisive test.

<table><tr><td align="center"><a href="images/screenshot-15.png"><img src="images/screenshot-15.png" alt="All five actions allowed in simulator; delivery still temporarily Failed." width="850"></a></td></tr></table>

<p><sub><strong>Screenshot 15:</strong> All five actions allowed in simulator; delivery still temporarily Failed.</sub></p>

### 6.5 Operational recovery

After the IAM change, the automatically created log group appeared without recreating the Flow Log or manually creating the destination. The two log streams had event timestamps. This establishes actual delivery recovery, not just a configuration correction. The final CLI verification is recorded in Section 09.

| Property | Observed value |
|---|---|
| Log group | /aws/vpc-logs |
| Log class | Standard |
| Region | us-east-1 |
| Retention | Never expire |
| Customer-managed KMS key | None configured |
| Deletion protection | Off |
| Streams | 2 |

IAM changes and log delivery are asynchronous; the immediate Failed status alone did not justify another configuration change. The eventual delivery recovery after restoring the missing permissions supports the identified root cause.

<table><tr><td align="center"><a href="images/screenshot-16.png"><img src="images/screenshot-16.png" alt="CloudWatch log group and two automatically created ENI streams." width="850"></a></td></tr></table>

<p><sub><strong>Screenshot 16:</strong> CloudWatch log group and two automatically created ENI streams.</sub></p>

<p align="center"><img src="images/recovery.svg" alt="IAM troubleshooting lifecycle" width="850"></p>

*Actual remediation sequence; the Flow Log was not recreated.*

> [!IMPORTANT]
> A successful create operation is not equivalent to successful service delivery. Verify the role's saved permissions and the real destination, rather than relying on the review page. If the error persists, investigate the trust policy, effective permissions, destination and any applicable organization restrictions before granting additional access.

## 07 Inspecting actual ACCEPT records

CloudWatch created the following interface-specific streams:

| Log stream | Instance association |
|---|---|
| eni-0830419b78464f672-all | Private EC2 (confirmed by prior interface output and actual records) |
| eni-0e32df48aba39de04-all | Public EC2 (inferred from the remaining stream; no separate ENI lookup recorded) |

I opened the private interface stream and inspected two directional SSH records. The destination/source endpoints established that these were inter-subnet packets between the public and private hosts.

<p align="center"><img src="images/log-streams.svg" alt="CloudWatch log group and interface streams" width="850"></p>

*Two streams were created automatically; each monitored ENI has its own stream.*

<table><tr><td align="center"><a href="images/screenshot-17.png"><img src="images/screenshot-17.png" alt="Private ENI stream showing NODATA and accepted bidirectional SSH records." width="850"></a></td></tr></table>

<p><sub><strong>Screenshot 17:</strong> Private ENI stream showing NODATA and accepted bidirectional SSH records.</sub></p>

### 7.1 Decoding the actual records

At CloudWatch event time `2026-12-04 02:43:32 UTC`, I observed these two records (account ID redacted):

```text
2 <ACCOUNT-ID> eni-0830419b78464f672 10.0.0.31 10.0.2.81 55320 22 6 2 104 1796352212 1796352213 ACCEPT OK
2 <ACCOUNT-ID> eni-0830419b78464f672 10.0.2.81 10.0.0.31 22 55320 6 1 52 1796352212 1796352213 ACCEPT OK
```

| Field | Client → server | Server → client |
|---|---|---|
| version | 2 | 2 |
| interface-id | eni-0830419b78464f672 | eni-0830419b78464f672 |
| srcaddr | 10.0.0.31 | 10.0.2.81 |
| dstaddr | 10.0.2.81 | 10.0.0.31 |
| srcport | 55320 | 22 |
| dstport | 22 | 55320 |
| protocol | 6 (TCP) | 6 (TCP) |
| packets | 2 | 1 |
| bytes | 104 | 52 |
| start | 1796352212 | 1796352212 |
| end | 1796352213 | 1796352213 |
| action | ACCEPT | ACCEPT |
| log-status | OK | OK |

These are traffic aggregates, not a full SSH session transcript or proof of particular TCP flags. The 22 → 55320 return record demonstrates the reverse destination port required by stateless subnet filtering. The record's account field is omitted here for publication.

<p align="center"><img src="images/actual-ssh-records.svg" alt="Actual bidirectional SSH records" width="850"></p>

*The actual source and destination fields support a bidirectional SSH flow.*

### 7.2 Interpreting collection status

| log-status | Meaning |
|---|---|
| OK | Flow records were collected normally |
| NODATA | No traffic was recorded for the interface during the interval |
| SKIPDATA | Some records were skipped due to internal capacity constraints or errors |

The first visible event was `NODATA`, which is not a delivery failure. The subsequent `ACCEPT OK` records confirmed normal collection. The action and log-status fields represent different concepts.

## 08 Real-world network security analysis

While reviewing rejected traffic, I observed many unfamiliar public IP addresses attempting to communicate with `10.0.0.31`. This prompted a quantitative investigation rather than a conclusion based solely on the number of sources. A public IPv4 endpoint is exposed to unsolicited internet traffic, and automated scanners regularly probe addresses and ports. The source IPs alone do not prove malicious intent or a particular attack.

One cropped view also showed `10.0.0.31` as a source, so I explicitly filtered by destination to isolate inbound traffic. The cropped view did not expose the full record schema.

<table><tr><td align="center"><a href="images/screenshot-18.png"><img src="images/screenshot-18.png" alt="Cropped rejected-traffic inventory with many distinct external addresses." width="850"></a></td></tr></table>

<p><sub><strong>Screenshot 18:</strong> Cropped rejected-traffic inventory with many distinct external addresses.</sub></p>

### 8.1 CloudWatch Log Analytics

I opened CloudWatch → Log Management → `/aws/vpc-logs` → View in Logs Insights. The console redirected me to the updated Log Analytics experience, which combines Logs Insights, Live Tail and Contributor Insights. I used Logs Insights query language (QL) with `/aws/vpc-logs`, Standard class, Last 1 hour and UTC time. The console showed 28 discovered fields.

The `SOURCE` line was supplied by this console experience. The remaining commands used discovered field names such as `srcAddr`, `dstAddr`, `dstPort`, `protocol`, `packets`, `bytes` and `action`. These are Logs Insights QL expressions, not standard SQL.

<table><tr><td align="center"><a href="images/screenshot-19.png"><img src="images/screenshot-19.png" alt="Updated Log Analytics interface with the selected group and one-hour scope." width="850"></a></td></tr></table>

<p><sub><strong>Screenshot 19:</strong> Updated Log Analytics interface with the selected group and one-hour scope.</sub></p>

### 8.2 Grouping rejected inbound traffic by port

I ran the following query to group rejected inbound flows by destination port and protocol, sorted by total packets:

```sql
SOURCE "/aws/vpc-logs" START=-1h END=0s
| filter action = "REJECT" and dstAddr = "10.0.0.31"
| stats count(*) as rejectedFlows,
        count_distinct(srcAddr) as uniqueIPs,
        sum(packets) as totalPackets,
        sum(bytes) as totalBytes
        by dstPort, protocol
| sort totalPackets desc
| limit 20
```

| Operation | Reason |
|---|---|
| filter | Restrict to rejected inbound traffic for the test instance |
| count(*) | Count aggregated flow records, not necessarily connection attempts |
| count_distinct | Count distinct observed source addresses (may approximate high cardinality) |
| sum(packets), sum(bytes) | Quantify traffic volume |
| by dstPort, protocol | Compare targeted services and transport protocols |
| sort / limit | Rank and display the highest packet-count groups |

The console reported 417 records scanned, 57.9 KB scanned, 1.6 seconds execution time and 372 matched records, with 20 grouped result rows displayed. The following seven rows were fully visible.

<table><tr><td align="center"><a href="images/screenshot-20.png"><img src="images/screenshot-20.png" alt="Rejected-traffic grouped query and ranked destination-port results." width="850"></a></td></tr></table>

<p><sub><strong>Screenshot 20:</strong> Rejected-traffic grouped query and ranked destination-port results.</sub></p>

| Destination port | Protocol | Rejected flows | Distinct IPs | Packets | Bytes |
|---:|---|---:|---:|---:|---:|
| 3001 | TCP (6) | 18 | 14 | 64 | 3,840 |
| 30303 | UDP (17) | 4 | 4 | 8 | 1,074 |
| 80 | TCP (6) | 7 | 6 | 8 | 420 |
| 50013 | TCP (6) | 1 | 1 | 7 | 420 |
| 443 | TCP (6) | 5 | 5 | 6 | 336 |
| 22 | TCP (6) | 3 | 3 | 3 | 132 |
| 55374 | TCP (6) | 1 | 1 | 3 | 180 |

Port 3001 had the highest visible packet count, but 64 packets and 3,840 bytes do not themselves indicate a high-volume flood. Port numbers can suggest common service conventions, but do not prove which application or scanner generated the traffic.

<p align="center"><img src="images/rejected-packets.svg" alt="Rejected packets by destination port" width="850"></p>

### 8.3 Aggregating overall rejected traffic

I removed the grouping and result limit to calculate one overall summary:

```sql
SOURCE "/aws/vpc-logs" START=-1h END=0s
| filter action = "REJECT" and dstAddr = "10.0.0.31"
| stats count(*) as rejectedFlows,
        count_distinct(srcAddr) as uniqueIPs,
        sum(packets) as totalPackets,
        sum(bytes) as totalBytes
```

| Metric | Observed result |
|---|---:|
| Rejected flow records | 421 |
| Distinct source IPs | 392 |
| Packets | 482 |
| Bytes | 25,934 (25.934 decimal KB) |
| Records scanned | 471 |
| Data scanned | 65.4 KB |
| Query execution | 1.7 s |
| Packets per rejected record | 482 / 421 = 1.145 |
| Bytes per packet | 25,934 / 482 = 53.8 |
| Packet rate over selected hour | 482 / 3,600 = 0.134 packets/s |

The query used a moving one-hour window, so the matched count grew between queries as new records arrived. Actual log coverage was shorter than one hour because log delivery had recently recovered. The hourly average is therefore a window-normalized value, not the rate during the entire active capture period or a peak packet rate.

<table><tr><td align="center"><a href="images/screenshot-21.png"><img src="images/screenshot-21.png" alt="Overall traffic aggregate: 421 rejected flows, 392 sources, 482 packets, 25,934 bytes." width="850"></a></td></tr></table>

<p><sub><strong>Screenshot 21:</strong> Overall traffic aggregate: 421 rejected flows, 392 sources, 482 packets, 25,934 bytes.</sub></p>

<p align="center"><img src="images/observed-background.svg" alt="Observed rejected traffic" width="850"></p>

*Many different source IP addresses do not imply high packet volume or prove a DDoS attack.*

### 8.4 Isolating rejected SSH traffic

I filtered rejected traffic further to examine the individual records targeting destination port 22:

```sql
SOURCE "/aws/vpc-logs" START=-1h END=0s
| filter action = "REJECT"
    and dstAddr = "10.0.0.31"
    and dstPort = 22
| fields @timestamp, srcAddr, dstAddr, srcPort,
         dstPort, protocol, packets, bytes, action
| sort @timestamp desc
| limit 20
```

This query returned four records, all TCP (6), each with one packet and action REJECT. None matched my earlier trusted client address. These records were not the original controlled denial.

| Event time (Dec 4 UTC) | External source IP | Source port | Destination port | Packets | Bytes |
|---|---|---:|---:|---:|---:|
| 03:12:33 | 172.110.223.81 | 57118 | 22 | 1 | 40 |
| 02:59:36 | 78.155.201.246 | 46596 | 22 | 1 | 40 |
| 02:46:34 | 45.148.10.230 | 42008 | 22 | 1 | 40 |
| 02:43:34 | 37.221.79.38 | 51180 | 22 | 1 | 52 |
| **Total** | **4 distinct sources** | | | **4** | **172** |

<table><tr><td align="center"><a href="images/screenshot-22.png"><img src="images/screenshot-22.png" alt="Four individual rejected inbound SSH records from distinct external sources." width="850"></a></td></tr></table>

<p><sub><strong>Screenshot 22:</strong> Four individual rejected inbound SSH records from distinct external sources.</sub></p>

### 8.5 Evidence-based security conclusion

| Observation | Interpretation |
|---|---|
| Many distinct source IPs | Consistent with distributed internet background scanning; not proof of an attack |
| 482 rejected packets and 25,934 bytes | Very low observed aggregate volume |
| Four rejected SSH records | Sparse external probing consistent with the restricted SSH policy |
| REJECT action | Network controls rejected the particular captured flows |
| Console session interruption | Cannot be attributed to EC2 network traffic from these records |

The captured sample is consistent with routine automated scanning rather than a volumetric DDoS attack. This is not a guarantee of absence of an attack: Flow Logs is best-effort, the query considered only rejected inbound flows to one destination, and no CPU/network utilization, accepted-traffic rate, peak-rate or Shield telemetry was independently analyzed. The records do not identify the exact NACL or security group responsible for a particular denial. AWS console authentication is a separate management-plane function; any session interruption would require independent investigation, for example with CloudTrail sign-in events. No account compromise was established.

For production workloads, use restrictive security groups, private administrative access where possible, monitoring and alerting for unusual traffic, a defined log retention policy, and AWS Shield or other protection appropriate to the workload. An unfamiliar IP address should not be automatically classified as a malicious actor.

<p align="center"><img src="images/defense-in-depth.svg" alt="Network defense and independent management plane" width="850"></p>

*Multiple layers protect the instance; Flow Logs is evidence for network decisions, not account authentication.*

## 09 Final verification and resource state

I ran the same `describe-flow-logs` command used to diagnose the initial problem. The final output reported `SUCCESS`, `None` and `ACTIVE`, confirming delivery had recovered after the IAM policy was attached.

| Property | Initial diagnosis | Final validation |
|---|---|---|
| FlowLogStatus | ACTIVE | ACTIVE |
| DeliverLogsStatus | FAILED | SUCCESS |
| DeliverLogsErrorMessage | Access error | None |
| LogGroupName | /aws/vpc-logs | /aws/vpc-logs |
| IAM inline policy | Missing | Attached; all five actions simulated as allowed |
| Log records | Destination absent | Actual ACCEPT and REJECT records delivered |

<table><tr><td align="center"><a href="images/screenshot-23.png"><img src="images/screenshot-23.png" alt="Final CLI status showing SUCCESS, no error, and ACTIVE Flow Log." width="850"></a></td></tr></table>

<p><sub><strong>Screenshot 23:</strong> Final CLI status showing SUCCESS, no error, and ACTIVE Flow Log.</sub></p>

This closed the incident: the missing permissions were corrected and the original Flow Log successfully delivered records. The terminal-only controlled denial and independently captured external REJECT records were deliberately kept distinct.

I deleted the temporary VPC Flow Log, the `/aws/vpc-logs` CloudWatch log group, and its dedicated IAM service role with embedded policy during cleanup. The VPC, both EC2 instances, NACLs, route tables, Internet Gateway and SSH key pair were retained for subsequent activities. The final cleanup was reported rather than captured in deletion screenshots. Retaining the VPC and compute resources means EC2, EBS and public IPv4 charges may continue until those resources are removed or stopped as applicable.

## 10 SAA-C03 review and production design

> [!TIP]
> **Q1. Do VPC Flow Logs contain full packet payloads?** No. They collect flow metadata, which is useful for network diagnostics but not packet content inspection.
>
> **Q2. What is the difference between the role trust policy and permissions policy?** Trust defines who may assume the role; permissions define what the assumed role can do. Both must be effective for delivery.
>
> **Q3. Can a Flow Log be Active while delivery fails?** Yes. The configuration resource can exist even when destination authorization fails; inspect DeliverLogsStatus and the actual destination.
>
> **Q4. Does NODATA indicate a failed delivery?** No. It indicates no recorded traffic for that interval; SKIPDATA indicates missing records.
>
> **Q5. Can a default REJECT record identify the exact rejecting rule?** No. Correlate the observed flow with route, NACL and security-group configuration.
>
> **Q6. Does a one-minute aggregation interval guarantee delivery in one minute?** No. Aggregation and asynchronous publication latency are different.
>
> **Q7. Is a high count of distinct source addresses proof of DDoS?** No. Examine packet/byte volume, rates, service impact and additional telemetry.
>
> **Q8. Why delete the log group independently of the Flow Log?** Stopping collection does not delete historical CloudWatch data. A Never expire retention policy can leave ongoing storage charges.

**Key takeaway:** Observability requires operational verification. A resource can be correctly created but unable to deliver data; IAM diagnostics, effective permissions and the final output together establish the remediation. The actual security investigation demonstrates why traffic counts should be interpreted in context.

## 11 AWS cost estimate

Illustrative monthly scenario in `us-east-1`: 730 hours for the two reused Linux t3.micro instances, two assumed 8 GiB gp3 disks, one public IPv4, 1 GB of VPC vended log ingestion, 0.2 GB-month of stored compressed logs, and 2 GB of Logs Insights data scanned. The volume, disk capacity, compressed storage and query scan assumptions are illustrative, not actual measured charges. Standard vended-log tier pricing is used before discounts, credits and taxes.

| Item | Calculation | Monthly USD |
|---|---|---:|
| Vended log ingestion to CloudWatch | 1 GB × $0.50 | 0.50 |
| Log archive storage | 0.2 GB-month × $0.03 | 0.006 |
| Logs Insights query scans | 2 GB × $0.005 | 0.01 |
| IAM role / policy | No separate hourly charge | 0.00 |
| **Incremental logging estimate** | Rounded | **0.52** |
| Reused EC2 compute | 2 × 730 × $0.0104 | 15.18 |
| Assumed gp3 storage | 16 × $0.08 | 1.28 |
| Public IPv4 | 730 × $0.005 | 3.65 |
| **Illustrative combined estimate** | Rounded | **20.63** |

The 25,934 bytes in the rejected-traffic query were network traffic bytes, not log ingestion volume. The displayed KB scanned are query scan measurements, not the total stored volume. These are different billing dimensions. Actual fees depend on account-wide vended-log tiers, retention, compression, query scan volumes, data transfer and eligibility for credits. No actual billing report was collected. The shared infrastructure must not be counted as a new charge in each implementation. Pricing references: [Amazon CloudWatch pricing](https://aws.amazon.com/cloudwatch/pricing/) · [EC2 T3 pricing](https://aws.amazon.com/ec2/instance-types/t3/) · [EBS gp3 pricing](https://aws.amazon.com/ebs/general-purpose/) · [VPC pricing](https://aws.amazon.com/vpc/pricing/).

## 12 Technical competencies and references

| Skill | Demonstrated work |
|---|---|
| IAM service authorization | Configured trust and corrected inline permissions |
| VPC monitoring | Created VPC-wide Flow Logs with All traffic and one-minute aggregation |
| AWS CLI diagnostics | Retrieved resource and delivery state, examined role policies and corrected attachment |
| IAM Policy Simulator | Evaluated required CloudWatch Logs actions |
| CloudWatch Logs | Verified group and per-ENI stream creation |
| Flow record interpretation | Decoded version 2 fields and bidirectional SSH flows |
| Logs Insights QL | Filtered, grouped, aggregated and ranked rejected traffic |
| Network security analysis | Quantified background traffic and stated limits of evidence |
| Lifecycle management | Removed dedicated logging resources while retaining shared infrastructure |

### Command reference

| Command | Function |
|---|---|
| `ssh -o ConnectTimeout=10 -i ...` | Generate controlled SSH traffic |
| `curl -I --connect-timeout 10 ...` | Generate HTTPS HEAD request |
| `curl --connect-timeout 10 ...` | Query external public source address |
| `aws ec2 describe-flow-logs` | Inspect resource and delivery state |
| `aws iam list-role-policies` | Inspect attached inline policy names |
| `aws iam put-role-policy` | Create or update an inline role policy |
| `aws iam get-role` | Retrieve role ARN dynamically |
| `aws iam simulate-principal-policy` | Evaluate the requested actions |
| Logs Insights QL `filter`, `stats`, `sort`, `limit` | Query network records |

The full commands and query strings appear in their respective sections. Resource IDs and IPs are historical training values; substitute your own resources for a new deployment.

### Official AWS references

- [VPC Flow Logs](https://docs.aws.amazon.com/vpc/latest/userguide/flow-logs.html)
- [IAM role for CloudWatch log delivery](https://docs.aws.amazon.com/vpc/latest/userguide/flow-logs-iam-role.html)
- [Creating CloudWatch-destination Flow Logs](https://docs.aws.amazon.com/vpc/latest/userguide/flow-logs-cwl-create-flow-log.html)
- [Troubleshooting Flow Logs](https://docs.aws.amazon.com/vpc/latest/userguide/flow-logs-troubleshooting.html)
- [Flow Log record fields and aggregation](https://docs.aws.amazon.com/vpc/latest/userguide/flow-log-records.html)
- [Flow Log examples](https://docs.aws.amazon.com/vpc/latest/userguide/flow-logs-records-examples.html)
- [Flow Log limitations](https://docs.aws.amazon.com/vpc/latest/userguide/flow-logs-limitations.html)
- [IAM Policy Simulator](https://docs.aws.amazon.com/IAM/latest/UserGuide/access_policies_testing-policies.html)
- [CloudWatch Logs Insights](https://docs.aws.amazon.com/AmazonCloudWatch/latest/logs/AnalyzingLogData.html)
- [Discovered fields](https://docs.aws.amazon.com/AmazonCloudWatch/latest/logs/CWL_AnalyzeLogData-discoverable-fields.html)
- [Logs Insights stats command](https://docs.aws.amazon.com/AmazonCloudWatch/latest/logs/CWL_QuerySyntax-Stats.html)
- [CloudTrail sign-in events](https://docs.aws.amazon.com/awscloudtrail/latest/userguide/cloudtrail-event-reference-aws-console-sign-in-events.html)
- [CloudWatch pricing](https://aws.amazon.com/cloudwatch/pricing/)
