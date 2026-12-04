<p align="center"><img src="../../assets/global-accelerator-banner.svg" alt="AWS Training by SRKN — AWS Global Accelerator" width="850"></p>

# AWS Global Accelerator
**ANYCAST / TCP / HEALTH CHECKS / MULTI-AZ FAILOVER**

I implemented AWS Global Accelerator using the two EC2 instances from [Amazon EFS](../Lab24-Amazon-EFS/Amazon-EFS.md), within the network established in [Network Access Control Lists](../Lab21-Network-ACLs/Network-ACLs.md). I installed Apache, created individually identifiable websites and deployed a standard accelerator with two static Anycast IPv4 addresses and HTTP health checks.

I verified direct access to each server, then accessed both through the accelerator. I deliberately stopped Apache on one instance to test application failure detection, verified that both public accelerator addresses reached the remaining healthy server, and restarted the service to demonstrate recovery. The public entry points remained unchanged throughout the experiment.

---

## Contents

- [01 Purpose and core concepts](#01-purpose-and-core-concepts)
- [02 Preparing the web servers](#02-preparing-the-web-servers)
- [03 Creating Global Accelerator](#03-creating-global-accelerator)
- [04 Deployment and health verification](#04-deployment-and-health-verification)
- [05 Testing both static IP addresses](#05-testing-both-static-ip-addresses)
- [06 Controlled failover and recovery](#06-controlled-failover-and-recovery)
- [07 Cleanup and final state](#07-cleanup-and-final-state)
- [08 Exam review and production considerations](#08-exam-review-and-production-considerations)
- [09 Cost estimate](#09-cost-estimate)
- [10 Technical competencies and references](#10-technical-competencies-and-references)

---

## Architecture Highlight

The following reflects the deployed architecture during the experiment. All accelerator resources, EC2 instances and the training VPC were subsequently deleted. The websites were separate local Apache documents, not served from the EFS share.

```mermaid
flowchart TB
 U[Internet clients] --> IP1[13.248.185.158]
 U --> IP2[99.83.237.110]
 IP1 --> GA[SY-Global-Accelerator]
 IP2 --> GA
 GA --> L[TCP listener 80]
 L --> EG[us-east-1 endpoint group 100 percent]
 subgraph VPC[SY-NACL-VPC 10.0.0.0/16]
  subgraph A[us-east-1a]
   SA[Apache A 10.0.0.31]
  end
  subgraph B[us-east-1b]
   SB[Apache B 10.0.1.138]
  end
 end
 EG -->|Weight 128| SA
 EG -->|Weight 128| SB
 EG -.->|HTTP health check /| SA
 EG -.->|HTTP health check /| SB
```

<p align="center"><img src="images/accelerator-architecture.svg" alt="Standard accelerator — deployed architecture" width="850"></p>

*Either static IP can reach either eligible endpoint; no permanent per-IP server mapping exists.*

## 01 Purpose and core concepts

Global Accelerator is a networking service that provides consistent public entry points and routes TCP or UDP traffic to application endpoints using the AWS global network. Anycast allows the same address to be advertised at multiple edge locations; routing can bring clients into the AWS network at a suitable edge. The service does not cache website content. With a standard accelerator, endpoint health and routing decisions determine eligible destinations.

| Industry | Use case |
|---|---|
| Online gaming | More consistent network paths for latency-sensitive connections |
| Financial applications | Stable entry addresses and resilient transaction connectivity |
| Global APIs | Public entry points that remain stable as endpoints change |
| Enterprise networking | IP allowlisting for fixed public addresses |
| Multi-Region disaster recovery | Route toward healthy regional endpoints when architecture supports it |

| Component | Function |
|---|---|
| Accelerator | Global entry point with static IPs and DNS name |
| Listener | Port or port range and TCP/UDP protocol |
| Endpoint group | Regional collection of endpoints; traffic dial controls its regional share |
| Endpoint | Supported EC2 instance, Elastic IP, ALB or NLB |
| Endpoint weight | Relative share of traffic within the group |
| Health check | Tests endpoint availability for routing decisions |

### 1.1 Comparison with other routing services

| Feature | Global Accelerator | CloudFront | Route 53 |
|---|---|---|---|
| Layer / mechanism | Transport-layer acceleration | HTTP(S) content delivery | DNS resolution |
| Caching | No | Supported | DNS records are cached according to TTL |
| Stable Anycast IPv4 | Two for IPv4 accelerator | Not the ordinary distribution model; optional static IP features exist | DNS answers, not a proxy entry point |
| Typical need | TCP/UDP applications and fixed entry addresses | Cacheable web assets and HTTP delivery | Domain naming and DNS routing policies |
| Failover | Health-based routing | Configurable origin failover | Health-aware DNS records subject to caching |

An ALB can route HTTP based on hostnames and paths; an NLB provides regional Layer 4 load balancing. These can be accelerator endpoints when an application requires a regional load balancer. Neither replaces the global entry layer in this architecture.

> [!IMPORTANT]
> **SAA-C03 EXAM CONNECTION:** Choose Global Accelerator for stable global IP entry points and TCP/UDP traffic optimization, not content caching. Choose CloudFront when edge caching and HTTP delivery are the primary needs.

### Knowledge check
**Question:** Does Global Accelerator make a copy of my web page at each edge location?  
**Answer:** No.  
**Reason:** It forwards connections to application endpoints rather than caching the content.

## 02 Preparing the web servers

I reused two running EC2 instances instead of launching new compute. Both used Amazon Linux 2023 and the same EC2 security group. Apache was installed directly on each host, and each website was written to its own `/var/www/html/index.html`, independent of the previously mounted EFS files.

| Property | Server A | Server B |
|---|---|---|
| EC2 name | SY-NACL-Test-EC2 | SY-EFS-EC2-B |
| Instance ID | `i-0b9b7b09774346ec7` | `i-0a90bb116130286a3` |
| Instance type | t3.micro | t3.micro |
| Region | us-east-1 | us-east-1 |
| AZ | us-east-1a | us-east-1b |
| Private IP | 10.0.0.31 | 10.0.1.138 |
| Public IP at test time | 54.84.207.79 | 34.201.25.107 |
| Subnet | SY-NACL-Public-A | SY-NACL-Public-B |
| VPC | SY-NACL-VPC | SY-NACL-VPC |
| Security group | SY-NACL-Test-SG | SY-NACL-Test-SG |

### 2.1 Install Apache on Server A

I used the existing SSH session on Server A. I installed Apache, enabled automatic service startup, and verified the active and enabled states.

```bash
sudo dnf install -y httpd
sudo systemctl enable --now httpd
systemctl is-active httpd
systemctl is-enabled httpd
```

Apache 2.4.71 was installed. `systemctl enable --now` both enables startup at boot and starts the service immediately.

<table><tr><td align="center"><a href="images/screenshot-01.png"><img src="images/screenshot-01.png" alt="Screenshot 01: Apache installation and active/enabled status on Server A." width="780"></a></td></tr></table>

<p><sub><strong>Screenshot 01:</strong> Apache installation and active/enabled status on Server A.</sub></p>

### 2.2 Create identifiable HTML pages

I created an orange-themed page for Server A and a blue-themed page for Server B. Each page displayed the application name, server identity, Region, AZ and private IP. Distinct visual identities allowed me to determine the serving endpoint without inferring it from the accelerator IP.

The `site/` directory includes reproducible HTML source for both pages, reconstructed from the commands and displayed results. The original terminal capture of the HTML creation command was not supplied. The source is a reproduction, not a recovered copy of the original disk file.

To recreate Server A's document, transfer `site/server-a.html` to the instance and install it as `/var/www/html/index.html`. During the implementation I used a shell heredoc with `sudo tee`. I then ran the local HTTP check:

```bash
curl -I http://localhost
ls -lh /var/www/html/index.html
```

I reported a successful HTTP 200 response, but initially could not reach the site from my external browser. The later recovery capture (Screenshot 22) also independently shows a local 200 response for A.

> **Screenshot 02:** Initial local HTTP verification on Server A (reported). No standalone capture was supplied; the local response was reported and external access was verified in Screenshot 04.

### 2.3 Troubleshooting external HTTP access

The application responded locally, so I investigated the network controls instead of reinstalling Apache. The existing NACL permitted HTTP, but the shared EC2 security group allowed only SSH. I opened EC2 > Security Groups > SY-NACL-Test-SG > Edit inbound rules and added the following rule.

| Type | Protocol / port | Source | Purpose |
|---|---|---|---|
| SSH (existing) | TCP 22 | My public IP /32 | Restricted administration |
| HTTP (added) | TCP 80 | 0.0.0.0/0 | Public demonstration website |

Security group ID: `sg-08421f1f0ccf9f7d4`. I retained the existing SSH restriction. Opening HTTP to all IPv4 addresses was intentional for the public demonstration. Since both EC2 instances used this group, one change applied to both. The source workstation IP in the screenshot was masked before publication.

<table><tr><td align="center"><a href="images/screenshot-03.png"><img src="images/screenshot-03.png" alt="Screenshot 03: HTTP ingress rule added alongside restricted SSH." width="780"></a></td></tr></table>

<p><sub><strong>Screenshot 03:</strong> HTTP ingress rule added alongside restricted SSH.</sub></p>

<p align="center"><img src="images/http-troubleshooting.svg" alt="Local success does not prove network reachability" width="850"></p>

*The security group modification resolved the observed external access problem.*

I opened `http://54.84.207.79` and verified the orange Server A website. The browser indicated Not secure because this exercise used plaintext HTTP rather than HTTPS.

<table><tr><td align="center"><a href="images/screenshot-04.png"><img src="images/screenshot-04.png" alt="Screenshot 04: Server A website accessed directly through its EC2 public IP." width="702"></a></td></tr></table>

<p><sub><strong>Screenshot 04:</strong> Server A website accessed directly through its EC2 public IP.</sub></p>

### 2.4 Prepare Server B

I repeated the Apache installation and service verification on the second instance. I created the blue-themed page using the same approach, substituting the B identity, private address and AZ. The local HTTP check returned 200 OK, with an 839-byte HTML file, and the public browser test displayed Server B.

```bash
sudo dnf install -y httpd
sudo systemctl enable --now httpd
systemctl is-active httpd
systemctl is-enabled httpd
curl -I http://localhost
ls -lh /var/www/html/index.html
```

I did not need to modify the security group a second time.

<table><tr><td align="center"><a href="images/screenshot-05.png"><img src="images/screenshot-05.png" alt="Screenshot 05: Apache installed and enabled on Server B." width="780"></a></td></tr></table>

<p><sub><strong>Screenshot 05:</strong> Apache installed and enabled on Server B.</sub></p>

<table><tr><td align="center"><a href="images/screenshot-06.png"><img src="images/screenshot-06.png" alt="Screenshot 06: Server B local HTTP 200 response and file verification." width="682"></a></td></tr></table>

<p><sub><strong>Screenshot 06:</strong> Server B local HTTP 200 response and file verification.</sub></p>

<table><tr><td align="center"><a href="images/screenshot-07.png"><img src="images/screenshot-07.png" alt="Screenshot 07: Server B website accessed directly through its EC2 public IP." width="701"></a></td></tr></table>

<p><sub><strong>Screenshot 07:</strong> Server B website accessed directly through its EC2 public IP.</sub></p>

> [!TIP]
> **Knowledge check:** If localhost returns 200 but external HTTP fails, should I assume the web server is broken? **No.** Local checks bypass VPC network filters; verify the public addressing, routing, NACL, security group and service binding separately.

## 03 Creating Global Accelerator

### 3.1 Basic settings

I opened Global Accelerator > Create accelerator and chose a standard accelerator. Standard routing is designed for health-based endpoint selection; custom routing maps external address/port combinations to specific destinations and is not the appropriate mode for this automatic failover test.

| Setting | Actual value |
|---|---|
| Name | SY-Global-Accelerator |
| Type | Standard |
| IP address type | IPv4 |
| Address pool | Amazon for both addresses |
| Tags | Project=SY-AWS-Training; Purpose=GlobalTrafficOptimization |

<table><tr><td align="center"><a href="images/screenshot-08.png"><img src="images/screenshot-08.png" alt="Screenshot 08: Standard accelerator settings and resource tags." width="780"></a></td></tr></table>

<p><sub><strong>Screenshot 08:</strong> Standard accelerator settings and resource tags.</sub></p>

### 3.2 Listener

I configured one TCP listener on port 80. No HTTPS listener was needed because neither server had a TLS certificate configured. The listener accepts transport connections rather than interpreting HTTP paths for routing.

| Setting | Value |
|---|---|
| Port | 80 |
| Protocol | TCP |
| Client affinity | None |

With client affinity None, Global Accelerator uses a five-tuple flow hash (source/destination IP, source/destination port, protocol) to select an endpoint. Source IP affinity instead uses a two-tuple hash. Connection persistence and network routing can influence what a browser observes; a refresh does not guarantee alternating servers.

<table><tr><td align="center"><a href="images/screenshot-09.png"><img src="images/screenshot-09.png" alt="Screenshot 09: TCP port 80 listener with client affinity None." width="780"></a></td></tr></table>

<p><sub><strong>Screenshot 09:</strong> TCP port 80 listener with client affinity None.</sub></p>

### 3.3 Regional endpoint group and health checks

I selected Northern Virginia as the only endpoint group, set its traffic dial to 100%, and chose HTTP rather than the initial TCP health check. HTTP checks verify that the application responds on the configured path. I also shortened the interval from 30 to 10 seconds to make the planned failure experiment more responsive.

| Setting | Actual value |
|---|---|
| Region | us-east-1 |
| Traffic dial | 100% |
| Port overrides | None |
| Health check protocol | HTTP |
| Health check port | 80 |
| Health check path | `/` |
| Interval | 10 seconds |
| Threshold | 3 consecutive checks |

A threshold of three controls the health-state transition, not a guaranteed exactly 30-second failover SLA. Check timing, distributed health evaluation and routing convergence can vary. For ALB/NLB endpoints, the load balancer health check configuration is used instead. For EC2 endpoints, the health checker traffic must be permitted by the network rules.

<table><tr><td align="center"><a href="images/screenshot-10.png"><img src="images/screenshot-10.png" alt="Screenshot 10: Corrected HTTP health check settings and regional traffic dial." width="780"></a></td></tr></table>

<p><sub><strong>Screenshot 10:</strong> Corrected HTTP health check settings and regional traffic dial.</sub></p>

<p align="center"><img src="images/health-checks.svg" alt="Application-level endpoint monitoring" width="850"></p>

*Health monitoring is independent of the accelerator provisioning state.*

### 3.4 Register both EC2 endpoints

I added the two instances to the same regional endpoint group with equal weights. EC2 client IP preservation was enabled automatically. The target security and network rules therefore need to accept the actual relevant client traffic, in addition to health checker traffic.

| Setting | A | B |
|---|---|---|
| Endpoint type | EC2 instance | EC2 instance |
| Endpoint ID | `i-0b9b7b09774346ec7` | `i-0a90bb116130286a3` |
| Weight | 128 | 128 |
| Client IP preservation | Enabled | Enabled |
| Cross-account attachment | Not selected | Not selected |

Weights are relative values from 0 to 255. Equal weights imply equal nominal proportions (128 / 256 = 50% each), not guaranteed equal counts in a small test or strict round-robin routing. The regional traffic dial controls regional allocation, not the split between these two servers.

<table><tr><td align="center"><a href="images/screenshot-11.png"><img src="images/screenshot-11.png" alt="Screenshot 11: Both EC2 endpoints selected with equal weight and client IP preservation." width="780"></a></td></tr></table>

<p><sub><strong>Screenshot 11:</strong> Both EC2 endpoints selected with equal weight and client IP preservation.</sub></p>

<p align="center"><img src="images/endpoint-weights.svg" alt="Relative endpoint weights" width="850"></p>

*Illustrative weights only; actual traffic distribution was not measured.*

### 3.5 Create the accelerator

I created the accelerator. AWS assigned two static IPv4 addresses and a generated DNS name. Initially the deployment was in progress.

| Property | Actual value |
|---|---|
| Accelerator ID | `4236cdbf-3f3b-4656-8638-c1ed9eee024a` |
| Static IP 1 | 13.248.185.158 |
| Static IP 2 | 99.83.237.110 |
| DNS name | `a866293577dcdbee4.awsglobalaccelerator.com` |
| Created | Dec 4, 2026, 07:46 UTC (console minute precision) |
| State | Enabled |
| Initial deployment | In progress |

The two IPs remain associated with the accelerator over its lifetime. They are not bound individually to EC2 endpoints; deleting the accelerator relinquishes these AWS-assigned addresses.

<table><tr><td align="center"><a href="images/screenshot-12.png"><img src="images/screenshot-12.png" alt="Screenshot 12: Successful creation and assignment of both static IPv4 addresses." width="780"></a></td></tr></table>

<p><sub><strong>Screenshot 12:</strong> Successful creation and assignment of both static IPv4 addresses.</sub></p>

## 04 Deployment and health verification

During initial provisioning, the console reported two unhealthy endpoints and displayed a health check warning. Both servers had already passed independent direct browser tests, but those tests did not prove that the accelerator's health checks had completed. I did not change the server or network configuration in response to the initial warning.

<table><tr><td align="center"><a href="images/screenshot-13.png"><img src="images/screenshot-13.png" alt="Screenshot 13: Initial provisioning status and two unhealthy endpoints." width="780"></a></td></tr></table>

<p><sub><strong>Screenshot 13:</strong> Initial provisioning status and two unhealthy endpoints.</sub></p>

Both endpoints became healthy while global provisioning was still in progress. The accelerator then reached Deployed status, with all endpoints healthy. No corrective configuration change was necessary. The initial condition was consistent with normal startup health evaluation; I did not inspect a detailed service reason code and cannot prove its internal cause.

<table><tr><td align="center"><a href="images/screenshot-14.png"><img src="images/screenshot-14.png" alt="Screenshot 14: Deployed and enabled accelerator with all endpoints healthy." width="780"></a></td></tr></table>

<p><sub><strong>Screenshot 14:</strong> Deployed and enabled accelerator with all endpoints healthy.</sub></p>

I opened the listener and regional endpoint group to confirm both individual health states and client IP preservation. The HTTP settings matched the values I selected.

<table><tr><td align="center"><a href="images/screenshot-15.png"><img src="images/screenshot-15.png" alt="Screenshot 15: Regional endpoint group and both healthy EC2 endpoints." width="780"></a></td></tr></table>

<p><sub><strong>Screenshot 15:</strong> Regional endpoint group and both healthy EC2 endpoints.</sub></p>

<p align="center"><img src="images/deployment-lifecycle.svg" alt="Observed deployment lifecycle" width="850"></p>

*The warning resolved without configuration changes; endpoint health and deployment are separate states.*

## 05 Testing both static IP addresses

I opened the two accelerator addresses in separate browser tabs. The first displayed Server A's orange website; the second displayed Server B's blue website. These were actual observations, not permanent assignments.

| Tested address | Observed responder | Result |
|---|---|---|
| `http://13.248.185.158` | Server A (10.0.0.31) | Successful |
| `http://99.83.237.110` | Server B (10.0.1.138) | Successful |

This proved successful end-to-end application connectivity through both static entry points. The test did not establish a latency improvement, multi-Region routing or a statistically equal traffic split. I recorded the DNS name but did not separately test it.

<table><tr><td align="center"><a href="images/screenshot-16.png"><img src="images/screenshot-16.png" alt="Screenshot 16: First accelerator address reaches Server A." width="697"></a></td></tr></table>

<p><sub><strong>Screenshot 16:</strong> First accelerator address reaches Server A.</sub></p>

<table><tr><td align="center"><a href="images/screenshot-17.png"><img src="images/screenshot-17.png" alt="Screenshot 17: Second accelerator address reaches Server B." width="704"></a></td></tr></table>

<p><sub><strong>Screenshot 17:</strong> Second accelerator address reaches Server B.</sub></p>

> [!NOTE]
> **Key takeaway:** Both public addresses expose the same accelerator and the same pool of eligible endpoints. The next experiment demonstrates why it would be incorrect to assume a permanent one-address-to-one-server relationship.

## 06 Controlled failover and recovery

### 6.1 Simulate an application failure

I stopped the Apache service on Server A, not the EC2 instance. This isolated the application failure while leaving the host, network interface and SSH session operating.

```bash
hostname
sudo systemctl stop httpd
systemctl is-active httpd
```

The hostname identified `ip-10-0-0-31.ec2.internal` and the service reported `inactive`.

<table><tr><td align="center"><a href="images/screenshot-18.png"><img src="images/screenshot-18.png" alt="Screenshot 18: Apache stopped on Server A; service status inactive." width="542"></a></td></tr></table>

<p><sub><strong>Screenshot 18:</strong> Apache stopped on Server A; service status inactive.</sub></p>

I revisited both accelerator addresses. The first address, which previously displayed Server A, now displayed Server B. The second also displayed Server B. I did not edit the endpoint group, weights, DNS or entry-point addresses.

<table><tr><td align="center"><a href="images/screenshot-19.png"><img src="images/screenshot-19.png" alt="Screenshot 19: First static IP reaches Server B after Server A stops." width="672"></a></td></tr></table>

<p><sub><strong>Screenshot 19:</strong> First static IP reaches Server B after Server A stops.</sub></p>

<table><tr><td align="center"><a href="images/screenshot-20.png"><img src="images/screenshot-20.png" alt="Screenshot 20: Second static IP also reaches Server B during the failure." width="705"></a></td></tr></table>

<p><sub><strong>Screenshot 20:</strong> Second static IP also reaches Server B during the failure.</sub></p>

### 6.2 Confirm automatic health detection

I returned to the endpoint group in the console and observed Server A as Unhealthy and Server B as Healthy. The application traffic observed in the browser was therefore consistent with automatic health-based routing.

<table><tr><td align="center"><a href="images/screenshot-21.png"><img src="images/screenshot-21.png" alt="Screenshot 21: Server A unhealthy and Server B healthy." width="780"></a></td></tr></table>

<p><sub><strong>Screenshot 21:</strong> Server A unhealthy and Server B healthy.</sub></p>

<p align="center"><img src="images/failover.svg" alt="Controlled application failure — observed result" width="850"></p>

*Server A was excluded from the observed healthy path after Apache stopped. Its EC2 instance was still running.*

### 6.3 Restore Apache and verify automatic recovery

I restarted Apache on Server A and verified the local application response.

```bash
sudo systemctl start httpd
systemctl is-active httpd
curl -I http://localhost
```

The service became active and returned HTTP/1.1 200 OK at 08:04:14 UTC on December 4, 2026.

<table><tr><td align="center"><a href="images/screenshot-22.png"><img src="images/screenshot-22.png" alt="Screenshot 22: Apache restarted and local HTTP 200 response restored." width="580"></a></td></tr></table>

<p><sub><strong>Screenshot 22:</strong> Apache restarted and local HTTP 200 response restored.</sub></p>

The endpoint group subsequently displayed both instances as Healthy. I then accessed the first static IP again and observed Server A's orange page, proving that the recovered endpoint was receiving traffic again.

<table><tr><td align="center"><a href="images/screenshot-23.png"><img src="images/screenshot-23.png" alt="Screenshot 23: Both endpoints return to Healthy status." width="780"></a></td></tr></table>

<p><sub><strong>Screenshot 23:</strong> Both endpoints return to Healthy status.</sub></p>

<table><tr><td align="center"><a href="images/screenshot-24.png"><img src="images/screenshot-24.png" alt="Screenshot 24: First static IP reaches recovered Server A." width="682"></a></td></tr></table>

<p><sub><strong>Screenshot 24:</strong> First static IP reaches recovered Server A.</sub></p>

<p align="center"><img src="images/recovery.svg" alt="Automatic recovery — observed result" width="850"></p>

*Recovery was verified using both console health status and an actual browser response.*

### 6.4 Consolidated test results

| Phase | Server A | Server B | Static IP 1 | Static IP 2 |
|---|---|---|---|---|
| Baseline | Healthy | Healthy | A | B |
| Apache stopped on A | Unhealthy | Healthy | B | B |
| Apache restored on A | Healthy | Healthy | A | Not retested in recovery phase |

> [!IMPORTANT]
> **SAA-C03 EXAM CONNECTION:** A standard accelerator uses health-based routing without requiring customers to change the accelerator addresses. Existing TCP connections may fail during an outage; new connections can be routed to healthy endpoints. This test does not prove zero interruption or a guaranteed recovery time. If all endpoints are unhealthy, Global Accelerator can fail open and route to unhealthy endpoints, so redundant healthy capacity remains essential.

## 07 Cleanup and final state

After the final tests, I disabled and deleted `SY-Global-Accelerator`. Deleting the accelerator released its AWS-assigned static addresses and removed associated listener and endpoint group resources. I subsequently terminated both EC2 instances (and one other retained training instance), deleted the EFS file system and removed the training VPC with its dependencies. The web pages are no longer expected to be reachable at their historical addresses.

| Resource | Final state |
|---|---|
| SY-Global-Accelerator | Deleted (confirmed) |
| Listener and endpoint group | Removed with accelerator |
| Accelerator static IPs | Released with accelerator |
| EC2 A and B | Terminated (confirmed) |
| Training VPC | Deleted (confirmed) |
| EBS volumes / snapshots | None reported in N. Virginia |
| Elastic IPs / NAT Gateways | None reported |
| Previous CloudFront Free plan | Intentionally retained |

Disabling an accelerator alone does not stop hourly charges. Deletion is required. Billing data can lag, and a full account-wide audit of every Region was not independently completed. Routine deletion screenshots are not included.

## 08 Exam review and production considerations

| Question | Answer | Reason |
|---|---|---|
| Can either static IP reach either endpoint? | Yes | Both address the same accelerator, not a fixed backend. |
| Does client affinity None guarantee alternating requests? | No | Endpoint selection is flow-based, and browser connections can be reused. |
| How do weights and traffic dials differ? | Endpoint vs regional distribution | Weights divide traffic within a group; the dial controls regional allocation. |
| Is TCP:80 a Layer 7 listener? | No | The accelerator forwards transport connections, although the health check can use HTTP. |
| Why did A become unhealthy while EC2 remained running? | Apache stopped | The application no longer satisfied HTTP health checks. |
| Was multi-Region failover tested? | No | Both endpoints were in us-east-1; the exercise demonstrated multi-AZ application resilience. |
| Can disabling alone avoid the accelerator fixed fee? | No | Charges continue until deletion. |

For a production design, I would use HTTPS with appropriately managed certificates, place application instances in private subnets when suitable, and consider a regional ALB or NLB as the accelerator endpoint. I would use a dedicated application readiness path, scope security access according to client-IP preservation and health checker requirements, centralize logs, and configure alerting. A resilient multi-Region architecture also requires a data replication and recovery strategy; routing alone cannot make regional application state available elsewhere.

I deliberately extended the original exercise from one endpoint to two and tested failure and recovery. I selected port 80 only, used AL2023 package management rather than the older bootstrapping sequence, and added HTTP health checks. I did not use a VPN, perform geographically distributed tests, test DNS resolution independently, measure latency, establish a 50/50 split or simulate an entire AZ or Region failure. This is a verified functional demonstration, not a performance benchmark.

## 09 Cost estimate

Illustrative on-demand 730-hour month in us-east-1, before credits, taxes and variable data transfer. Two 8 GiB gp3 volumes are assumed for comparison; actual volume sizes were not independently verified in this activity.

| Component | Calculation | USD/month |
|---|---|---:|
| Global Accelerator fixed fee | 730 × $0.025 | $18.25 |
| Two accelerator IPv4 addresses | 2 × 730 × $0.005 | $7.30 |
| Two t3.micro Linux instances | 2 × 730 × $0.0104 | $15.18 |
| Two EC2 public IPv4 addresses | 2 × 730 × $0.005 | $7.30 |
| Two 8 GiB gp3 volumes | 16 × $0.08 | $1.28 |
| Illustrative total | Before variable data transfer | **$49.31** |

Accelerator-only incremental fixed cost is $25.55/month including its two IPv4 addresses. Data Transfer-Premium (DT-Premium) depends on the traffic's dominant direction, AWS Region and edge location, in addition to ordinary transfer rates. T3 surplus CPU credits and other retained resources may also add costs. EFS cost is excluded from this table; compute and EC2 public IPs were reused and should not be counted twice in a combined estimate. These are not measured invoice amounts; the accelerator was deleted after a short training session.

## 10 Technical competencies and references

| Skill | Evidence |
|---|---|
| Linux web hosting | Apache installed, enabled and verified on both hosts |
| Application identification | Distinct HTML/CSS pages for endpoint observation |
| Network troubleshooting | Diagnosed local success vs external HTTP failure |
| Global routing | Standard accelerator, static IPv4 addresses, TCP listener |
| Regional endpoint configuration | Traffic dial, weights, client IP preservation |
| Health-based resilience | Observed failure detection, failover and recovery |
| Resource lifecycle | Accelerator disabled and deleted; shared infrastructure removed |

### Command reference

| Command | Purpose |
|---|---|
| `sudo dnf install -y httpd` | Install Apache |
| `sudo systemctl enable --now httpd` | Start and enable Apache |
| `systemctl is-active httpd` | Check active state |
| `systemctl is-enabled httpd` | Check boot startup |
| `curl -I http://localhost` | Inspect local HTTP response headers |
| `ls -lh /var/www/html/index.html` | Verify HTML document |
| `sudo systemctl stop httpd` | Simulate an application failure |
| `sudo systemctl start httpd` | Restore Apache |

### Official references

- [How Global Accelerator works](https://docs.aws.amazon.com/global-accelerator/latest/dg/introduction-how-it-works.html)
- [Create a standard accelerator](https://docs.aws.amazon.com/global-accelerator/latest/dg/getting-started-standard.html)
- [Endpoint health checks](https://docs.aws.amazon.com/global-accelerator/latest/dg/about-endpoint-groups-health-check-options.html)
- [Client affinity](https://docs.aws.amazon.com/global-accelerator/latest/dg/about-listeners-client-affinity.html)
- [Endpoint weights](https://docs.aws.amazon.com/global-accelerator/latest/dg/about-endpoints-endpoint-weights.html)
- [Global Accelerator pricing](https://aws.amazon.com/global-accelerator/pricing/)
- [EC2 T3 pricing](https://aws.amazon.com/ec2/instance-types/t3/), [Public IPv4 pricing](https://aws.amazon.com/vpc/pricing/), [EBS pricing](https://aws.amazon.com/ebs/pricing/)
- [SAA-C03 exam guide](https://docs.aws.amazon.com/aws-certification/latest/solutions-architect-associate-03/solutions-architect-associate-03.html)

---
**AWS Training by SRKN**
