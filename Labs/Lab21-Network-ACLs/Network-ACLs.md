<p align="center"><img src="../../assets/network-acls-banner.svg" alt="AWS Training by SRKN — Network Access Control Lists" width="850"></p>

# Network Access Control Lists
**AMAZON VPC / NETWORK ACLS / EC2 / SSH / NETWORK SECURITY**

I built a dedicated two-AZ VPC from scratch, configured separate network ACLs for public and private subnets, and validated subnet-level packet filtering with a Linux EC2 instance. I deliberately changed SSH access from Allow to Deny and then restored it, while retaining the instance-level security group.

The resulting network became the foundation for the subsequent [NAT Gateway](../Lab22-NAT-Gateway/NAT-Gateway.md) and [VPC Flow Logs](../Lab23-VPC-Flow-Logs/VPC-Flow-Logs.md) implementations. The detailed VPC and EC2 provisioning techniques are covered in [AWS CLI — Building the AWS Networking Environment](../Lab01-AWS-CLI/AWS-CLI-LAB.md#01-building-the-aws-networking-environment) and [EC2 Bootstrapping — instance configuration](../Lab02-EC2-Bootstrapping/EC2-Bootstrapping-Lab.md).

---

## Contents

- [01 Purpose and core concepts](#01-purpose-and-core-concepts)
- [02 Network foundation and topology](#02-network-foundation-and-topology)
- [03 Public network ACL](#03-public-network-acl)
- [04 Private network ACL](#04-private-network-acl)
- [05 EC2 validation and explicit denial](#05-ec2-validation-and-explicit-denial)
- [06 Results and production considerations](#06-results-and-production-considerations)
- [07 AWS cost estimate](#07-aws-cost-estimate)
- [08 Technical competencies and references](#08-technical-competencies-and-references)

---

## 01 Purpose and core concepts

A network access control list (NACL) is a stateless packet filter attached to a subnet. Every subnet has exactly one associated NACL; one NACL can serve several subnets. A custom NACL begins with an implicit catch-all denial in both directions, while the VPC default NACL initially permits all traffic. Rules are evaluated from the lowest number upward, and evaluation ends at the first match. The final `*` rule cannot be removed.

| Industry use case | Reason to use a NACL |
|---|---|
| Public web tier | Restrict subnet boundary traffic to required services and return paths |
| Segmented application tiers | Apply common subnet-level controls independently of application security groups |
| Incident containment | Temporarily deny a specific network source or destination port |
| Defense in depth | Add a second filtering boundary around instances |

| Property | Security group | Network ACL |
|---|---|---|
| Scope | Network interface / instance | Subnet boundary |
| State | Stateful | Stateless |
| Rules | Allow only | Allow and Deny |
| Evaluation | All applicable allows | First matching numbered rule |
| Return traffic | Automatically allowed for tracked permitted flows | Explicit reverse-direction allowance required |

A NACL cannot replace a security group, and neither creates a route. For successful traffic, routing, both applicable NACL directions, and the relevant security groups must permit communication.

<p align="center"><img src="images/nacl-layers.svg" alt="Defense in depth" width="850"></p>

*Layered traffic authorization; both filtering mechanisms must permit the relevant flow.*

## 02 Network foundation and topology

I created `SY-NACL-VPC` in US East (N. Virginia) with CIDR `10.0.0.0/16`, default tenancy, DNS resolution enabled and DNS hostnames disabled. The following records the implemented topology; detailed creation procedures are linked in the introduction.

<table><tr><td align="center"><a href="images/screenshot-01.png"><img src="images/screenshot-01.png" alt="VPC creation and Available state." width="850"></a></td></tr></table>

<p><sub><strong>Screenshot 01:</strong> VPC creation and Available state.</sub></p>

I created four subnets across two Availability Zones. The subnet CIDRs do not overlap.

| Subnet | CIDR | Availability Zone | Route table |
|---|---|---|---|
| SY-NACL-Public-A | 10.0.0.0/24 | us-east-1a | SY-NACL-Public-RT |
| SY-NACL-Public-B | 10.0.1.0/24 | us-east-1b | SY-NACL-Public-RT |
| SY-NACL-Private-A | 10.0.2.0/24 | us-east-1a | Main |
| SY-NACL-Private-B | 10.0.3.0/24 | us-east-1b | Main |

<table><tr><td align="center"><a href="images/screenshot-02.png"><img src="images/screenshot-02.png" alt="Four available subnets in two Availability Zones." width="850"></a></td></tr></table>

<p><sub><strong>Screenshot 02:</strong> Four available subnets in two Availability Zones.</sub></p>

I created and attached `SY-NACL-IGW` (`igw-048b1b66acb5ddbe8`) to the VPC. The gateway is the route target for public internet access, not a security filter.

<table><tr><td align="center"><a href="images/screenshot-03.png"><img src="images/screenshot-03.png" alt="Internet Gateway attached to the VPC." width="850"></a></td></tr></table>

<p><sub><strong>Screenshot 03:</strong> Internet Gateway attached to the VPC.</sub></p>

I configured `SY-NACL-Public-RT` (`rtb-01be785ae29e01d33`) with the existing `10.0.0.0/16 → local` route and `0.0.0.0/0 → SY-NACL-IGW`. The two public subnets were explicitly associated; private subnets remained on the main route table. A public route does not itself assign a public address to an instance.

<table><tr><td align="center"><a href="images/screenshot-04.png"><img src="images/screenshot-04.png" alt="Public route table with local and Internet Gateway routes configured." width="850"></a></td></tr></table>

<p><sub><strong>Screenshot 04:</strong> Public route table with local and Internet Gateway routes configured.</sub></p>

<table><tr><td align="center"><a href="images/screenshot-05.png"><img src="images/screenshot-05.png" alt="Explicit public subnet associations; private subnets remain on the main route table." width="850"></a></td></tr></table>

<p><sub><strong>Screenshot 05:</strong> Explicit public subnet associations; private subnets remain on the main route table.</sub></p>

### Architecture Highlight

```mermaid
flowchart TB
    Internet[Internet] --> IGW[SY-NACL-IGW]
    subgraph VPC[SY-NACL-VPC · 10.0.0.0/16]
      IGW --> RT[Public RT · 0.0.0.0/0 to IGW]
      RT --> PN[SY-Public-NACL]
      PN --> PA[Public A · 10.0.0.0/24 · AZ a]
      PN --> PB[Public B · 10.0.1.0/24 · AZ b]
      PA --> EC2[SY-NACL-Test-EC2 · 10.0.0.31]
      MR[Main RT · local only] --> PR[SY-Private-NACL]
      PR --> PRA[Private A · 10.0.2.0/24 · AZ a]
      PR --> PRB[Private B · 10.0.3.0/24 · AZ b]
    end
```

<p align="center"><img src="images/nacl-architecture.svg" alt="Actual public/private NACL topology" width="850"></p>

*The NACLs were associated with pairs of subnets; only the public EC2 was deployed during this implementation.*

> [!IMPORTANT]
> A public subnet has a route to an internet gateway; a private subnet does not. A public EC2 additionally needs a public IPv4 address for direct IPv4 internet communication.

## 03 Public network ACL

I created `SY-Public-NACL` (`acl-017b289793b058c82`) and inspected its initial implicit denial before attaching it to the subnets. Configuring rules before association avoided an accidental interruption.

<table><tr><td align="center"><a href="images/screenshot-06.png"><img src="images/screenshot-06.png" alt="New custom public NACL with initial catch-all denial." width="850"></a></td></tr></table>

<p><sub><strong>Screenshot 06:</strong> New custom public NACL with initial catch-all denial.</sub></p>

### 3.1 Inbound rules

I configured the following IPv4 TCP rules. `TRUSTED-IP/32` denotes my authorized client address, masked in the images. TCP 80 and 443 were allowed at the subnet boundary, while SSH and RDP had explicit trusted-source rules. The broad ephemeral allowance permits return packets for outbound TCP requests.

| Rule | Protocol | Destination port | Source | Action |
|---:|---|---|---|---|
| 100 | TCP | 80 | 0.0.0.0/0 | Allow |
| 110 | TCP | 443 | 0.0.0.0/0 | Allow |
| 200 | TCP | 22 | TRUSTED-IP/32 | Allow |
| 210 | TCP | 3389 | TRUSTED-IP/32 | Allow |
| 300 | TCP | 1024–65535 | 0.0.0.0/0 | Allow |
| * | All | All | 0.0.0.0/0 | Deny |

<table><tr><td align="center"><a href="images/screenshot-07.png"><img src="images/screenshot-07.png" alt="Final public inbound rules with corrected ephemeral port range." width="850"></a></td></tr></table>

<p><sub><strong>Screenshot 07:</strong> Final public inbound rules with corrected ephemeral port range.</sub></p>

### 3.2 Outbound rules

| Rule | Protocol | Destination port | Destination | Action |
|---:|---|---|---|---|
| 100 | TCP | 1024–65535 | 0.0.0.0/0 | Allow |
| 200 | TCP | 80 | 0.0.0.0/0 | Allow |
| 300 | TCP | 443 | 0.0.0.0/0 | Allow |
| 400 | TCP | 22 | 10.0.2.0/24 | Allow |
| 410 | TCP | 22 | 10.0.3.0/24 | Allow |
| * | All | All | 0.0.0.0/0 | Deny |

These rules permit responses to incoming SSH clients on their temporary source ports, outbound HTTP/HTTPS, and SSH from public subnets to the two private subnets.

<table><tr><td align="center"><a href="images/screenshot-08.png"><img src="images/screenshot-08.png" alt="Public outbound rules including ephemeral and private SSH destinations." width="850"></a></td></tr></table>

<p><sub><strong>Screenshot 08:</strong> Public outbound rules including ephemeral and private SSH destinations.</sub></p>

I associated the public NACL with both public subnets after configuring both directions.

<table><tr><td align="center"><a href="images/screenshot-09.png"><img src="images/screenshot-09.png" alt="Public NACL associated with Public A and Public B." width="850"></a></td></tr></table>

<p><sub><strong>Screenshot 09:</strong> Public NACL associated with Public A and Public B.</sub></p>

<p align="center"><img src="images/public-traffic.svg" alt="Public NACL — outbound HTTPS and return" width="850"></p>

*NACLs use destination ports in each direction; the reverse packet has a different destination port.*

## 04 Private network ACL

I created `SY-Private-NACL` (`acl-08e1bd9b882ba8399`). Like the public NACL, its starting state denied all unmatched traffic.

<table><tr><td align="center"><a href="images/screenshot-10.png"><img src="images/screenshot-10.png" alt="Initial custom private NACL." width="850"></a></td></tr></table>

<p><sub><strong>Screenshot 10:</strong> Initial custom private NACL.</sub></p>

### 4.1 Inbound rules

| Rule | Protocol | Destination port | Source | Action |
|---:|---|---|---|---|
| 100 | TCP | 22 | 10.0.0.0/24 | Allow |
| 110 | TCP | 22 | 10.0.1.0/24 | Allow |
| 200 | TCP | 1433 | 10.0.3.0/24 | Allow |
| 210 | TCP | 1433 | 10.0.2.0/24 | Allow |
| 300 | TCP | 1024–65535 | 0.0.0.0/0 | Allow |
| * | All | All | 0.0.0.0/0 | Deny |

The SSH rules permit public-tier administrative connections. The SQL Server rules express an intended database-tier boundary; no SQL Server was deployed or tested.

<table><tr><td align="center"><a href="images/screenshot-11.png"><img src="images/screenshot-11.png" alt="Final private inbound rules with both private CIDRs." width="850"></a></td></tr></table>

<p><sub><strong>Screenshot 11:</strong> Final private inbound rules with both private CIDRs.</sub></p>

### 4.2 Outbound rules

| Rule | Protocol | Destination port | Destination | Action |
|---:|---|---|---|---|
| 100 | TCP | 80 | 0.0.0.0/0 | Allow |
| 110 | TCP | 443 | 0.0.0.0/0 | Allow |
| 200 | TCP | 1024–65535 | 10.0.0.0/24 | Allow |
| 210 | TCP | 1024–65535 | 10.0.1.0/24 | Allow |
| * | All | All | 0.0.0.0/0 | Deny |

I configured outbound HTTPS/HTTP and return traffic to the public subnets. At this stage, the route table still had no internet default route for the private subnets; permission alone did not make the internet reachable.

<table><tr><td align="center"><a href="images/screenshot-12.png"><img src="images/screenshot-12.png" alt="Private outbound rules and implicit catch-all denial." width="850"></a></td></tr></table>

<p><sub><strong>Screenshot 12:</strong> Private outbound rules and implicit catch-all denial.</sub></p>

I associated the private NACL with both private subnets.

<table><tr><td align="center"><a href="images/screenshot-13.png"><img src="images/screenshot-13.png" alt="Private NACL associated with Private A and Private B." width="850"></a></td></tr></table>

<p><sub><strong>Screenshot 13:</strong> Private NACL associated with Private A and Private B.</sub></p>

<p align="center"><img src="images/private-ssh.svg" alt="Public-to-private SSH path" width="850"></p>

*Expected inter-subnet SSH path, later exercised during the NAT Gateway implementation.*

> [!WARNING]
> The broad TCP 1024–65535 rule overlaps RDP 3389 and SQL Server 1433. An Allow restricted to one source does not reject other sources; nonmatching packets continue to the broader Allow. Therefore the restricted service rules alone do not enforce exclusive source access. In production, use appropriately scoped ephemeral ranges and/or lower-numbered explicit denies after the intended allow rules, and restrictive security groups. The private outbound rules also do not explicitly provide a full cross-private-subnet database reply path. Neither RDP nor SQL Server was validated here.

## 05 EC2 validation and explicit denial

I launched a Linux EC2 test instance in Public Subnet A and assigned `SY-NACL-Test-SG`. I used Amazon Linux 2023 rather than an older Amazon Linux image. The instance had IMDSv2 required and an automatically assigned public IPv4 address. The security group allowed only SSH from my trusted address and permitted outbound traffic.

| Setting | Value |
|---|---|
| Instance | SY-NACL-Test-EC2 |
| Instance ID | i-0b9b7b09774346ec7 |
| Instance type | t3.micro |
| Private IPv4 | 10.0.0.31 |
| Public IPv4 | 54.84.207.79 |
| Key pair | sy-aws-training |
| Security group | SY-NACL-Test-SG / sg-08421f1f0ccf9f7d4 |
| Subnet | SY-NACL-Public-A |

<table><tr><td align="center"><a href="images/screenshot-14.png"><img src="images/screenshot-14.png" alt="Running Amazon Linux EC2 instance in Public Subnet A." width="850"></a></td></tr></table>

<p><sub><strong>Screenshot 14:</strong> Running Amazon Linux EC2 instance in Public Subnet A.</sub></p>

<table><tr><td align="center"><a href="images/screenshot-15.png"><img src="images/screenshot-15.png" alt="SSH restricted security group and outbound Allow all." width="850"></a></td></tr></table>

<p><sub><strong>Screenshot 15:</strong> SSH restricted security group and outbound Allow all.</sub></p>

### 5.1 Baseline — SSH allowed

From Windows PowerShell, I connected with my existing private key and verified identity, host and uptime. The key remained local.

```powershell
ssh -i "sy-aws-training.pem" ec2-user@54.84.207.79
```

```bash
hostname
whoami
uptime
```

The hostname was `ip-10-0-0-31.ec2.internal` and the user was `ec2-user`.

<table><tr><td align="center"><a href="images/screenshot-16.png"><img src="images/screenshot-16.png" alt="Successful baseline SSH connection and Linux verification commands." width="850"></a></td></tr></table>

<p><sub><strong>Screenshot 16:</strong> Successful baseline SSH connection and Linux verification commands.</sub></p>

### 5.2 Negative test — explicit denial

I edited only inbound rule 200 on `SY-Public-NACL`, changing SSH from Allow to Deny for the existing trusted source. The EC2 security group remained unchanged. A new connection attempt timed out, demonstrating that a security group Allow cannot override a NACL Deny.

```powershell
ssh -o ConnectTimeout=10 -i "sy-aws-training.pem" ec2-user@54.84.207.79
```

<table><tr><td align="center"><a href="images/screenshot-17.png"><img src="images/screenshot-17.png" alt="Public NACL rule 200 explicitly denies SSH." width="850"></a></td></tr></table>

<p><sub><strong>Screenshot 17:</strong> Public NACL rule 200 explicitly denies SSH.</sub></p>

<table><tr><td align="center"><a href="images/screenshot-18.png"><img src="images/screenshot-18.png" alt="New SSH connection timed out on TCP port 22." width="850"></a></td></tr></table>

<p><sub><strong>Screenshot 18:</strong> New SSH connection timed out on TCP port 22.</sub></p>

I restored the rule to Allow and repeated the same SSH command. The login succeeded, and the host and user matched the baseline. This isolated the changed variable to the NACL rule.

<table><tr><td align="center"><a href="images/screenshot-19.png"><img src="images/screenshot-19.png" alt="SSH connectivity restored following rule 200 recovery." width="850"></a></td></tr></table>

<p><sub><strong>Screenshot 19:</strong> SSH connectivity restored following rule 200 recovery.</sub></p>

<p align="center"><img src="images/ssh-rule-evaluation.svg" alt="Controlled SSH rule evaluation" width="850"></p>

*Observed Allow → Deny → Allow behavior; no changes to the security group were required.*

## 06 Results and production considerations

| Verification | Result |
|---|---|
| Public/private NACL creation | Verified |
| Association of all four subnets | Verified |
| Initial SSH | Successful |
| Explicit NACL denial | Timeout |
| Restoration | Successful |
| RDP, HTTP listeners, SQL Server | Not tested |

I retained the VPC, both NACLs, route tables, Internet Gateway, EC2 instance and key pair for the next networking implementation. No teardown was performed at this stage. The NACL rule range and destination corrections are reflected in the final configuration rather than superseded screenshots.

> [!IMPORTANT]
> **SAA-C03:** A security group tracks permitted connections. A NACL evaluates the inbound and outbound packets independently. To diagnose failures, verify route tables, NACL rule precedence, return-port rules, security groups and the target service. A timeout alone cannot identify the failing layer; the controlled change in this exercise provided the causal evidence.

> [!TIP]
> **Q1. Can one subnet use two NACLs simultaneously?** No. Each subnet has one associated NACL; a NACL can cover multiple subnets.
>
> **Q2. Why does an inbound SSH Allow need an outbound ephemeral Allow?** TCP replies target the client's temporary source port. The stateless NACL does not infer return authorization.
>
> **Q3. Can an SG override a NACL Deny?** No. Both controls must allow the packet.
>
> **Q4. Why can broad ephemeral rules weaken service-specific restrictions?** Later broad allows can match traffic that fails an earlier restricted-source allow. An explicit deny, narrower range or independent restrictive security group is needed.
>
> **Q5. Does a subnet become public when an instance receives a public IP?** No. The subnet must have a route to an internet gateway for direct internet access.

**Key takeaway:** Layered security is useful only when each rule's scope and ordering are understood. Testing a single change against an established baseline provides stronger evidence than a successful configuration screen alone.

## 07 AWS cost estimate

Illustrative `us-east-1` Linux On-Demand scenario: one t3.micro running for 730 hours, one public IPv4 address, and an assumed 8 GiB gp3 root disk (disk size was not verified). The estimate excludes credits, taxes, excess T3 CPU credits, paid data transfer and optional services.

| Item | Calculation | Monthly USD |
|---|---|---:|
| VPC, subnets, route tables, IGW, NACL, SG | No separate hourly charge for these basic resources | 0.00 |
| EC2 | 730 × $0.0104 | 7.59 |
| Public IPv4 | 730 × $0.005 | 3.65 |
| Assumed gp3 disk | 8 × $0.08 | 0.64 |
| **Illustrative total** | | **11.88** |

The shared EC2 cost is not additive across subsequent activities using the same instance. Actual charges were not measured. Pricing references: [EC2 T3 pricing](https://aws.amazon.com/ec2/instance-types/t3/) · [EBS gp3 pricing](https://aws.amazon.com/ebs/general-purpose/) · [VPC pricing](https://aws.amazon.com/vpc/pricing/).

## 08 Technical competencies and references

| Skill | Demonstrated work |
|---|---|
| VPC networking | Multi-AZ CIDR planning and route association |
| Subnet security | Separate public/private NACLs and ordered filtering |
| Instance security | Restricted SSH security group |
| Linux and SSH | Key-based login and identity/host verification |
| Controlled experimentation | Allow/Deny/Allow test with stable security group |

**Command reference:** `ssh -i`, `ssh -o ConnectTimeout=10`, `hostname`, `whoami`, `uptime` (shown with context above).

**Official AWS references:** 

- [Network ACL rules](https://docs.aws.amazon.com/vpc/latest/userguide/nacl-rules.html) · 
- [Custom NACLs and ephemeral ports](https://docs.aws.amazon.com/vpc/latest/userguide/custom-network-acl.html) · 
- [NACL associations](https://docs.aws.amazon.com/vpc/latest/userguide/network-acl-associations.html) · 
- [Security groups](https://docs.aws.amazon.com/vpc/latest/userguide/vpc-security-groups.html) · 
- [Internet gateways](https://docs.aws.amazon.com/vpc/latest/userguide/VPC_Internet_Gateway.html)
