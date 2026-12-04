<p align="center"><img src="../../assets/nat-gateway-banner.svg" alt="AWS Training by SRKN — AWS NAT Gateway" width="850"></p>

# AWS NAT Gateway
**AMAZON VPC / NAT GATEWAY / ELASTIC IP / EC2 / SSH / ROUTING**

I extended the VPC created in [Network Access Control Lists](../Lab21-Network-ACLs/Network-ACLs.md) to provide outbound internet connectivity for a private EC2 instance without assigning it a public IP address. I used a public EC2 bastion for SSH, established a baseline connectivity failure, created a public zonal NAT Gateway and compared the same HTTPS tests after updating the private route table.

The implementation also provided the two-instance network for [VPC Flow Logs](../Lab23-VPC-Flow-Logs/VPC-Flow-Logs.md). Detailed foundational networking and instance provisioning are documented in [AWS CLI — Building the AWS Networking Environment](../Lab01-AWS-CLI/AWS-CLI-LAB.md#01-building-the-aws-networking-environment) and [EC2 Bootstrapping — instance configuration](../Lab02-EC2-Bootstrapping/EC2-Bootstrapping-Lab.md).

---

## Contents

- [01 Purpose and core concepts](#01-purpose-and-core-concepts)
- [02 Implemented architecture and existing network](#02-implemented-architecture-and-existing-network)
- [03 Private EC2 and secure administrative access](#03-private-ec2-and-secure-administrative-access)
- [04 Baseline internet isolation](#04-baseline-internet-isolation)
- [05 Creating the public NAT Gateway](#05-creating-the-public-nat-gateway)
- [06 Configuring the private route table](#06-configuring-the-private-route-table)
- [07 Connectivity and address translation verification](#07-connectivity-and-address-translation-verification)
- [08 Resource cleanup and production lessons](#08-resource-cleanup-and-production-lessons)
- [09 AWS cost estimate](#09-aws-cost-estimate)
- [10 Technical competencies and references](#10-technical-competencies-and-references)

---

## 01 Purpose and core concepts

A public NAT Gateway allows private IPv4 workloads to initiate connections to destinations outside the VPC, including the internet, and receive the corresponding responses. It translates the source private address and port, while the Internet Gateway maps the NAT Gateway's private address to its associated Elastic IP for internet-bound traffic. It does not permit unsolicited inbound connections to the private instance.

| Industry use case | Purpose |
|---|---|
| Private application servers | Download operating system updates without public server IPs |
| Private container workloads | Access external package registries or APIs |
| Controlled egress | Present a stable public source IP to third-party allowlists |
| Multi-tier application | Keep application and database workloads away from direct internet ingress |

| Component | Function |
|---|---|
| Internet Gateway | Connects the VPC to the internet, mapping public IPv4 to private IPv4 |
| Public NAT Gateway | Translates outbound connections from private networks |
| Route table | Sends traffic to the appropriate target according to destination CIDR |
| Elastic IP | Stable public IPv4 allocated to the gateway |
| Bastion host | Provides a separately controlled administrative SSH path |

A NAT Gateway is not an inbound proxy, an application firewall, or a replacement for the security group and NACLs. It is managed by AWS; there is no EC2 operating system to patch and no security group attached to the NAT Gateway itself.

## 02 Implemented architecture and existing network

The existing VPC `SY-NACL-VPC` (`vpc-0724fd3754cd1cdc4`) in `us-east-1` had four subnets. I retained the public Internet Gateway and NACLs. The selected NAT placement was Public Subnet B, while the private instance was in Private Subnet A, so the NAT path crossed AZ boundaries.

| Subnet | CIDR | AZ | Role |
|---|---|---|---|
| SY-NACL-Public-A | 10.0.0.0/24 | us-east-1a | Bastion EC2 |
| SY-NACL-Public-B | 10.0.1.0/24 | us-east-1b | Public zonal NAT Gateway |
| SY-NACL-Private-A | 10.0.2.0/24 | us-east-1a | Private EC2 and NAT default route |
| SY-NACL-Private-B | 10.0.3.0/24 | us-east-1b | Local-only main route table |

### Architecture Highlight

```mermaid
flowchart TB
    Laptop[Local Windows SSH client] -->|TCP 22| IGW[Internet Gateway]
    subgraph VPC[SY-NACL-VPC · 10.0.0.0/16]
      subgraph A[us-east-1a]
        Bastion[Public A · bastion · 10.0.0.31]
        Private[Private A · EC2 · 10.0.2.81]
        PR[Private route table · 0.0.0.0/0 to NAT]
        Bastion -->|SSH proxy · local route| Private
        Private --> PR
      end
      subgraph B[us-east-1b]
        NAT[Public B · NAT · 10.0.1.182]
        PB[Public route table · 0.0.0.0/0 to IGW]
        Isolated[Private B · local-only]
        NAT --> PB
      end
      PR -->|Cross-AZ| NAT
    end
    IGW --> Bastion
    PB --> IGW
    IGW -->|Public source 54.146.98.12| Internet[External HTTPS service]
```

<p align="center"><img src="images/nat-architecture.svg" alt="Actual NAT Gateway and bastion topology" width="850"></p>

*The NAT Gateway was in a different AZ from the private EC2. Public and private paths were intentionally separate.*

This diagram depicts the configuration during the successful test, not the final post-cleanup state.

## 03 Private EC2 and secure administrative access

I launched a private Amazon Linux 2023 EC2 instance, with no public IPv4 address. I verified its actual placement in Private Subnet A after correcting an initial subnet selection. The final instance name remained `SY-NACL-Private-A`. An EC2 without a public IP can still reside in a public subnet; the route table defines subnet classification. An instance cannot be moved directly into another subnet; relaunching in the correct subnet is an appropriate solution for a disposable test workload.

| Setting | Final value |
|---|---|
| Instance name | SY-NACL-Private-A |
| Instance ID | i-0faf646c2c16380ad |
| Type | t3.micro |
| Subnet | SY-NACL-Private-A / subnet-0e68af9bb441c8645 |
| Private IPv4 | 10.0.2.81 |
| Public IPv4 | None |
| IMDSv2 | Required |
| Security group | SY-NAT-Private-SG / sg-02e8b0a718590b82c |
| Inbound | TCP 22 from sg-08421f1f0ccf9f7d4 (bastion SG) |
| Outbound | All IPv4 traffic |

I retained `SY-NACL-Test-EC2` (`10.0.0.31`, public IPv4 `54.84.207.79`) as the public bastion.

<table><tr><td align="center"><a href="images/screenshot-01.png"><img src="images/screenshot-01.png" alt="Running private EC2 in subnet 10.0.2.0/24 with no public IPv4." width="850"></a></td></tr></table>

<p><sub><strong>Screenshot 01:</strong> Running private EC2 in subnet 10.0.2.0/24 with no public IPv4.</sub></p>

<table><tr><td align="center"><a href="images/screenshot-02.png"><img src="images/screenshot-02.png" alt="Private security group permitting SSH only from the public EC2 security group." width="850"></a></td></tr></table>

<p><sub><strong>Screenshot 02:</strong> Private security group permitting SSH only from the public EC2 security group.</sub></p>

### 3.1 SSH ProxyCommand

From a local PowerShell tab, I opened an SSH connection through the public bastion. The `-W %h:%p` flag forwards the SSH byte stream through the bastion to the destination host and port; the local client authenticates to the private server. The PEM file was not copied onto either server.

```powershell
ssh -i "sy-aws-training.pem" -o "ProxyCommand=ssh -i sy-aws-training.pem -W %h:%p ec2-user@54.84.207.79" ec2-user@10.0.2.81
```

```bash
hostname
whoami
ip -4 addr
```

The private host returned `ip-10-0-2-81.ec2.internal`, user `ec2-user`, and `ens5` with `10.0.2.81/24`.

<table><tr><td align="center"><a href="images/screenshot-03.png"><img src="images/screenshot-03.png" alt="Successful private EC2 SSH session through the public bastion." width="850"></a></td></tr></table>

<p><sub><strong>Screenshot 03:</strong> Successful private EC2 SSH session through the public bastion.</sub></p>

<p align="center"><img src="images/bastion-access.svg" alt="Private administration via SSH proxy" width="850"></p>

*The administrative path remains separate from the subsequent NAT egress path.*

> [!IMPORTANT]
> **SAA-C03:** Intra-VPC private communication uses the local route and does not need a NAT Gateway. A security-group reference authorizes packets from associated network interfaces; it does not copy rules from the referenced group. For production administration, consider Systems Manager Session Manager with suitable IAM and connectivity, avoiding a public SSH endpoint.

## 04 Baseline internet isolation

I ran two HTTPS tests from the private EC2 session before deploying NAT:

```bash
curl -I --connect-timeout 10 https://aws.amazon.com
curl --connect-timeout 10 https://checkip.amazonaws.com
```

Both timed out: approximately 10,002 ms and 10,000 ms respectively. The private instance was reachable over the bastion path but could not reach the tested external services. The main route table contained the VPC local route only. The existing NACL allowed HTTPS and its required reverse ports; I used HTTPS rather than ICMP because ICMP was not explicitly allowed in these NACLs.

<table><tr><td align="center"><a href="images/screenshot-04.png"><img src="images/screenshot-04.png" alt="Private-instance HTTPS connectivity tests timed out before NAT deployment." width="850"></a></td></tr></table>

<p><sub><strong>Screenshot 04:</strong> Private-instance HTTPS connectivity tests timed out before NAT deployment.</sub></p>

<p align="center"><img src="images/before-nat.svg" alt="Before NAT Gateway" width="850"></p>

*Missing external route prevents internet access even when TCP 443 is allowed.*

## 05 Creating the public NAT Gateway

In VPC → NAT gateways → Create NAT gateway, I configured a public zonal NAT Gateway in Public Subnet B, allocated an Elastic IP and created the resource. A public zonal NAT Gateway must be placed in a subnet whose route table directs internet-bound traffic to the VPC Internet Gateway.

| Setting | Value |
|---|---|
| Name | SY-NAT-Gateway |
| Gateway ID | nat-077c5520d360a43e1 |
| Connectivity | Public |
| Availability mode | Zonal (subnet-based) |
| Subnet | SY-NACL-Public-B / subnet-0bb38962450cfc7ab |
| Availability Zone | us-east-1b |
| EIP | Allocated at creation |
| Project | SY-AWS-Training (requested tag) |
| Purpose | PrivateInternetAccess (requested tag) |

The gateway initially entered Pending state. The tags were requested in configuration; the screenshots do not show their saved values.

<table><tr><td align="center"><a href="images/screenshot-05.png"><img src="images/screenshot-05.png" alt="Public NAT Gateway created; initial Pending state." width="850"></a></td></tr></table>

<p><sub><strong>Screenshot 05:</strong> Public NAT Gateway created; initial Pending state.</sub></p>

### Zonal and Regional NAT Gateway choices

| Characteristic | Zonal (used here) | Regional |
|---|---|---|
| Deployment | Specific subnet in one AZ | VPC-level, automatic multi-AZ expansion supported |
| Public subnet placement | Required for traditional public NAT | Does not require a customer public subnet for NAT placement |
| Resilience | A single gateway is an AZ dependency | Designed for regional multi-AZ availability |
| Cost considerations | Hourly, processing, public IPv4 and possible cross-AZ data transfer | Per active AZ, processing and public IPv4 as applicable |

The deployed zonal architecture makes subnet routing and address translation explicit. In production, choose a NAT per workload AZ or evaluate Regional NAT Gateway according to availability and cost requirements. A single cross-AZ zonal gateway creates an additional dependency and potential regional transfer charges. See [AWS Regional NAT gateways](https://docs.aws.amazon.com/vpc/latest/userguide/nat-gateways-regional.html).

## 06 Configuring the private route table

I created a dedicated `SY-NAT-Private-RT` route table (`rtb-0d2215f04ba62fba7`) and added an IPv4 default route targeting the new NAT Gateway. The default route does not replace the local VPC route; longest-prefix matching preserves the more specific local path.

| Destination | Target | Observed state |
|---|---|---|
| 10.0.0.0/16 | local | Active |
| 0.0.0.0/0 | nat-077c5520d360a43e1 | Active |

<table><tr><td align="center"><a href="images/screenshot-06.png"><img src="images/screenshot-06.png" alt="Private route table with active local and NAT routes." width="850"></a></td></tr></table>

<p><sub><strong>Screenshot 06:</strong> Private route table with active local and NAT routes.</sub></p>

I explicitly associated only `SY-NACL-Private-A` with the new table. Private B remained on the main route table, preserving its local-only configuration.

<table><tr><td align="center"><a href="images/screenshot-07.png"><img src="images/screenshot-07.png" alt="Private A association; Private B remains on the main route table." width="850"></a></td></tr></table>

<p><sub><strong>Screenshot 07:</strong> Private A association; Private B remains on the main route table.</sub></p>

<p align="center"><img src="images/route-comparison.svg" alt="Route table selection" width="850"></p>

*Only Private A received the new NAT egress path.*

### Stateless filtering requirements

| Direction | Destination port | NACL rule |
|---|---|---|
| Private workload outbound HTTPS | TCP 443 | Private outbound 110 |
| Public NAT subnet inbound request | TCP 443 | Public inbound 110 |
| Public NAT subnet outbound request | TCP 443 | Public outbound 300 |
| Public NAT subnet inbound reply | TCP 1024–65535 | Public inbound 300 |
| Public NAT subnet outbound reply | TCP 1024–65535 | Public outbound 100 |
| Private workload inbound reply | TCP 1024–65535 | Private inbound 300 |

The existing rule set was sufficient for the tested HTTPS path. NAT Gateways use ephemeral ports in the range 1024–65535; restrict the actual network exposure at additional layers as appropriate. No NACL changes were made for this test.

## 07 Connectivity and address translation verification

From the same private session, I repeated the exact baseline commands. `curl -I` returned `HTTP/2 200`, and the external address service returned `54.146.98.12`. This confirmed successful internet egress without assigning a public IPv4 to the private EC2.

<table><tr><td align="center"><a href="images/screenshot-08.png"><img src="images/screenshot-08.png" alt="Successful HTTPS response and observed NAT public IP." width="850"></a></td></tr></table>

<p><sub><strong>Screenshot 08:</strong> Successful HTTPS response and observed NAT public IP.</sub></p>

I opened the NAT Gateway details and verified its Available state and assigned addresses. The observed external address exactly matched the associated Elastic IP.

<table><tr><td align="center"><a href="images/screenshot-09.png"><img src="images/screenshot-09.png" alt="Available public NAT Gateway and verified IPv4 address mapping." width="850"></a></td></tr></table>

<p><sub><strong>Screenshot 09:</strong> Available public NAT Gateway and verified IPv4 address mapping.</sub></p>

| Address stage | Verified value |
|---|---|
| Original private source | 10.0.2.81 |
| NAT Gateway private address | 10.0.1.182 |
| Gateway Elastic IP | 54.146.98.12 |
| External IP lookup | 54.146.98.12 |
| ENI | eni-0b5d6c48762d556ee |

The packet address transformation is an architectural explanation, not a packet capture. The observed end-to-end source IP and gateway details support the translation path.

<p align="center"><img src="images/actual-snat.svg" alt="Actual source address translation" width="850"></p>

*The public source observed by the external service matched the NAT Elastic IP.*

| Test | Before NAT | After NAT |
|---|---|---|
| SSH via bastion | Successful | Existing session continued |
| `curl -I` | Timeout | HTTP/2 200 |
| `checkip` | Timeout | 54.146.98.12 |
| Private instance public IPv4 | None | None |
| Security groups / NACLs | Configured | Unchanged |

> [!NOTE]
> A public NAT Gateway does not make the private instance publicly reachable. The address translation state is established by the initiating outbound connection; unsolicited inbound flows are not forwarded to the private EC2.

## 08 Resource cleanup and production lessons

I deleted the NAT Gateway after the validation, and released its Elastic IP. Both EC2 instances and the VPC infrastructure were retained for the next implementation. Removal of the obsolete NAT route was requested; its final route-table state was not independently verified. The separate unassociated Elastic IP was inspected but its origin and final release were not independently established.

| Resource | State at activity handoff |
|---|---|
| SY-NAT-Gateway | Deleted, verified in console |
| 54.146.98.12 | Released, confirmed during cleanup |
| Private route table | Retained; obsolete default route removal not independently verified |
| Both EC2 instances, VPC, NACLs, key pair | Retained |

A deleted gateway does not automatically release an Elastic IP or remove routes targeting it. When repeating the exercise, remove the obsolete default route and release the now-unassociated allocation. Deleting or stopping shared infrastructure should be coordinated with dependent applications.

> [!TIP]
> **Q1. Why is a NAT Gateway in a public subnet?** A zonal public NAT needs a path to the Internet Gateway so translated traffic can reach the internet.
>
> **Q2. Why does a private EC2 not require a public address?** The NAT Gateway and IGW perform translation on its behalf.
>
> **Q3. Does a NAT Gateway allow unsolicited inbound SSH?** No. A separate administrative access mechanism is required.
>
> **Q4. Why use a NAT Gateway in the same AZ as the workload?** It reduces cross-AZ transfer and avoids depending on a different AZ for egress.
>
> **Q5. Can a NAT Gateway have a security group?** No; control instance security groups, subnet NACLs and routes.
>
> **Q6. Why retain the local route?** It permits intra-VPC communication and is more specific than the default route.

**Key takeaway:** A private workload can access external services while remaining without a public IP. A route-table change, controlled baseline and source-address observation establish the actual behavior.

## 09 AWS cost estimate

Hypothetical 730-hour `us-east-1` monthly scenario with two Linux t3.micro instances, two assumed 8 GiB gp3 disks, one public EC2 address, one zonal NAT Gateway and its Elastic IP, and 10 GB of NAT-processed traffic. These are scenario assumptions, not measured usage. Prices exclude free-tier credits, taxes, excess CPU credits, cross-AZ and internet transfer fees.

| Item | Calculation | Monthly USD |
|---|---|---:|
| EC2 (two) | 2 × 730 × $0.0104 | 15.18 |
| Assumed gp3 (two) | 16 × $0.08 | 1.28 |
| Public IPv4 addresses (two) | 2 × 730 × $0.005 | 7.30 |
| Zonal NAT Gateway | 730 × $0.045 | 32.85 |
| NAT data processing | 10 × $0.045 | 0.45 |
| **Illustrative total** | | **57.06** |

Incremental NAT-specific cost in this scenario: **$36.95** (gateway, EIP and processing) before transfer charges. Actual gateway lifetime was brief and it was deleted after verification. Cross-AZ traffic may cost more; do not treat this estimate as a bill. For AWS service access, evaluate gateway endpoints for S3/DynamoDB and interface endpoints where appropriate. Pricing: [EC2 T3 pricing](https://aws.amazon.com/ec2/instance-types/t3/) · [EBS gp3 pricing](https://aws.amazon.com/ebs/general-purpose/) · [VPC pricing](https://aws.amazon.com/vpc/pricing/).

## 10 Technical competencies and references

| Skill | Demonstrated work |
|---|---|
| Private EC2 deployment | Correct subnet placement and no public IPv4 |
| Linux SSH | ProxyCommand forwarding with local key |
| Routing | Dedicated private table and selective subnet association |
| NAT | Zonal gateway provisioning and EIP mapping |
| Connectivity testing | Repeatable HTTPS tests before and after NAT |
| Cost-aware operations | Removed temporary gateway and released EIP |

**Command reference:** `ssh -i ... -o ProxyCommand=...`, `hostname`, `whoami`, `ip -4 addr`, `curl -I --connect-timeout 10`, `curl --connect-timeout 10` (full commands in Sections 03–04).

**Official AWS references:** 

- [NAT gateways](https://docs.aws.amazon.com/vpc/latest/userguide/vpc-nat-gateway.html)
- [Regional NAT](https://docs.aws.amazon.com/vpc/latest/userguide/nat-gateways-regional.html)
- [NAT pricing](https://docs.aws.amazon.com/vpc/latest/userguide/nat-gateway-pricing.html)
- [Route tables](https://docs.aws.amazon.com/vpc/latest/userguide/VPC_Route_Tables.html)
- [NACL ephemeral ports](https://docs.aws.amazon.com/vpc/latest/userguide/custom-network-acl.html)
- [Session Manager](https://docs.aws.amazon.com/systems-manager/latest/userguide/session-manager.html)
