<p align="center"><img src="../../assets/elastic-load-balancing-banner.svg" alt="AWS Training by SRKN — Elastic Load Balancing" width="850"></p>

# AWS Elastic Load Balancing — Multi-AZ Routing, Health Checks and Failover
**AMAZON VPC / AMAZON EC2 / CUSTOM AMI / CLASSIC LOAD BALANCER / APPLICATION LOAD BALANCER / NETWORK LOAD BALANCER / DNS / APACHE**

I implemented and compared three Elastic Load Balancing architectures in US East (N. Virginia), focusing on traffic distribution, application health, routing behavior and resilience across two Availability Zones. I built a dedicated VPC and deployed two Apache web servers with contrasting orange and blue pages so I could identify which backend served each request.

I deployed the first server using EC2 User Data and intentionally extended the exercise by creating a custom Amazon Machine Image (AMI) and launching the second server from it. The AMI was not required for load balancing; I chose this approach to practice image creation, reusable EC2 deployment and verification of inherited software and configuration.

I configured a Classic Load Balancer (CLB), an Application Load Balancer (ALB) with path-based routing, and a Network Load Balancer (NLB) with zonal IPv4 endpoints. I deliberately stopped and restarted Apache to test application-level failures, verified target health and DNS failover behavior, and compared routing before and after enabling cross-zone load balancing on the NLB. In the final PowerShell distribution exercise, I recorded **40 backend-identifying responses** from the two NLB IP addresses, with 20 responses from each backend overall.

---

## Contents

- [01 Purpose, Objectives and Core Concepts](#01-purpose-objectives-and-core-concepts)
- [02 Building the Multi-AZ VPC and Security Groups](#02-building-the-multi-az-vpc-and-security-groups)
- [03 Deploying EC2 Web Servers and a Custom AMI](#03-deploying-ec2-web-servers-and-a-custom-ami)
- [04 Implementing the Classic Load Balancer](#04-implementing-the-classic-load-balancer)
- [05 CLB Traffic Distribution, Failure and Recovery](#05-clb-traffic-distribution-failure-and-recovery)
- [06 Preparing ALB Target Groups and Web Paths](#06-preparing-alb-target-groups-and-web-paths)
- [07 Creating the Application Load Balancer](#07-creating-the-application-load-balancer)
- [08 ALB Path-Based Routing, Failure and Recovery](#08-alb-path-based-routing-failure-and-recovery)
- [09 Preparing and Creating the Network Load Balancer](#09-preparing-and-creating-the-network-load-balancer)
- [10 NLB Zonal Routing and DNS Failover](#10-nlb-zonal-routing-and-dns-failover)
- [11 NLB Cross-Zone Routing and Connection Distribution](#11-nlb-cross-zone-routing-and-connection-distribution)
- [12 Resource Cleanup and Final State](#12-resource-cleanup-and-final-state)
- [13 SAA-C03 Review and Production Design](#13-saa-c03-review-and-production-design)
- [14 AWS Cost Estimate — Monthly Usage Scenario](#14-aws-cost-estimate--monthly-usage-scenario)
- [15 Results, Technical Competencies and Skills Matrix](#15-results-technical-competencies-and-skills-matrix)
- [16 Consolidated Command Reference](#16-consolidated-command-reference)
- [17 AWS Documentation](#17-aws-documentation)

## Architecture Highlight

<p align="center"><img src="images/elb-architecture.svg" alt="Sequential CLB, ALB and NLB architectures using two EC2 web servers across two public subnets" width="900"></p>

The load balancers were deployed **sequentially, not as a chain**. The shared servers remained in the same VPC. The diagram shows the three configurations at their respective working stages, not three simultaneously running load balancers.

```mermaid
flowchart TD
    C["Browser / PowerShell"] --> IGW["Internet gateway"]
    subgraph VPC["SY-ELB-vpc · 10.0.0.0/16 · us-east-1"]
      direction TB
      CLB["CLB · HTTP:80 · direct registration"]
      ALB["ALB · HTTP:80 · path rules"]
      NLB["NLB · TCP:80 · two zonal IPv4 addresses"]
      TA["SY-ALB-TG-A"]
      TB["SY-ALB-TG-B"]
      TALL["SY-ALB-TG-All"]
      TN["SY-NLB-TG-All"]
      subgraph AZone["us-east-1a · public 10.0.1.0/24"]
        A["SY-ELB-EC2-A · 10.0.1.92 · Apache"]
      end
      subgraph BZone["us-east-1b · public 10.0.2.0/24"]
        B["SY-ELB-EC2-B · 10.0.2.177 · Apache"]
      end
      CLB --> A & B
      ALB -->|"/server-a/*"| TA --> A
      ALB -->|"/server-b/*"| TB --> B
      ALB -->|"Default"| TALL --> A & B
      NLB --> TN --> A & B
      A -.->|"Custom AMI clone"| B
    end
    IGW --> CLB & ALB & NLB
```

> [!NOTE]
> The NLB target group used TCP for forwarding and HTTP for its health checks. For the NLB, arrows to both EC2 instances represent the final cross-zone-enabled configuration. No Auto Scaling group, HTTPS certificate, Gateway Load Balancer or Envoy proxy was deployed in this activity.

## 01 Purpose, Objectives and Core Concepts

### 1.1 Purpose and objectives

Elastic Load Balancing provides a managed entry point that distributes client traffic among registered targets. Load balancer nodes operate in enabled Availability Zones and perform health-based routing. A load balancer improves application resilience when enough healthy backend capacity exists; it does not repair Apache or launch replacement EC2 instances by itself.

My objectives were to establish a two-AZ network, deploy visually distinct Apache servers, compare legacy and modern load balancers, verify default and content-based routing, test service interruption and recovery, and understand how NLB's zonal addresses and DNS change when health or cross-zone routing changes.

As an additional learning objective, I chose to practice creating an EBS-backed custom AMI and deploying an EC2 instance from it. This was an optional extension of the load balancing exercise, intended to compare image-based provisioning with repeating the original server installation and configuration.

### 1.2 Load balancer selection

| Type | OSI layer / protocol | Typical industry use | Implemented? |
|---|---|---|---|
| Classic Load Balancer (CLB) | Layer 4 / 7; TCP, SSL, HTTP, HTTPS | Legacy EC2 applications and migration studies | Yes |
| Application Load Balancer (ALB) | Layer 7; HTTP/HTTPS | Web applications, APIs, microservices, host/path routing | Yes |
| Network Load Balancer (NLB) | Layer 4; TCP/UDP/TLS and supported transport variants | Low-latency TCP services, static IP allowlists, transport workloads | Yes — TCP:80 |
| Gateway Load Balancer (GWLB) | Layer 3 gateway with GENEVE encapsulation | Scaling third-party firewalls and inspection appliances | Reviewed only |
| Elastic Load Balancing for Envoy | Managed Envoy proxy offering visible in console | Existing Envoy configurations and extensibility | Reviewed only |

### 1.3 Concepts that guide the implementation

| Concept | Meaning |
|---|---|
| Listener | Receives traffic on a configured protocol and port |
| Target group | Logical pool of registered endpoints for ALB or NLB; health checks apply per group |
| Health check | Periodic probe of service availability; independent of EC2 running state |
| Cross-zone load balancing | Allows a node to distribute traffic to targets in other enabled AZs when effective configuration permits |
| DNS name | Client entry point resolving to load balancer nodes; DNS caching affects changes |
| Deregistration / connection draining | Allows eligible in-flight requests or connections to finish during removal |
| Flow hash | NLB selects a target for a TCP connection using connection attributes rather than HTTP path |

### 1.4 Industry use cases

A retail website can route `/orders/` and `/catalog/` to separate ALB target groups. A partner-facing TCP service can expose NLB addresses for firewall allowlisting. A legacy application can migrate from CLB to ALB or NLB depending on its protocol. A security inspection architecture may instead use GWLB; it is not a replacement for an HTTP application router.

> [!TIP]
> **Knowledge Check:** Does adding a load balancer guarantee availability?
>
> **Answer:** No. Backend capacity, healthy targets, routing, security, and application dependencies must also be resilient.

## 02 Building the Multi-AZ VPC and Security Groups

### 2.1 Dedicated network configuration

I opened **VPC → Create VPC → VPC and more** and used the `SY-ELB` name prefix. The wizard created a dedicated VPC with two public subnets, an internet gateway and public routing. I selected no private subnets, NAT gateways or endpoints; the lab needed only public subnets for the load balancers and training EC2 hosts. DNS hostnames and DNS resolution were enabled.

| Setting | My configuration |
|---|---|
| Region | `us-east-1` (N. Virginia) |
| VPC | `SY-ELB-vpc` |
| VPC ID | `vpc-095f5fae1337f9303` |
| CIDR | `10.0.0.0/16` |
| Public subnet A | `SY-ELB-subnet-public1-us-east-1a` — `10.0.1.0/24` |
| Subnet A ID / AZ ID | `subnet-084d48d2e88dbbccb` / `use1-az6` |
| Public subnet B | `SY-ELB-subnet-public2-us-east-1b` — `10.0.2.0/24` |
| Subnet B ID / AZ ID | `subnet-0283f579048c91664` / `use1-az1` |
| Public route table | `SY-ELB-rtb-public` (wizard preview) |
| IPv6 | None |
| Tenancy | Default |
| Private subnets / NAT / VPC endpoints | 0 / None / None |
| DNS settings | Both enabled |
| Tags | `Project=SY-AWS-Training`, `Purpose=ElasticLoadBalancing` |

Each `/24` contains 256 addresses, of which five are reserved by AWS. I selected two AZs so the same architecture could support each of the three load balancer types.

<table><tr><td align="center"><a href="images/screenshot-01.png"><img src="images/screenshot-01.png" alt="Screenshot 01: VPC and more wizard with SY-ELB prefix and 10.0.0.0/16 IPv4 CIDR." width="900"></a></td></tr></table>

<p><sub><strong>Screenshot 01:</strong> VPC and more wizard with SY-ELB prefix and 10.0.0.0/16 IPv4 CIDR.</sub></p>

<table><tr><td align="center"><a href="images/screenshot-02.png"><img src="images/screenshot-02.png" alt="Screenshot 02: Two public /24 subnets in us-east-1a and us-east-1b; zero private subnets." width="900"></a></td></tr></table>

<p><sub><strong>Screenshot 02:</strong> Two public /24 subnets in us-east-1a and us-east-1b; zero private subnets.</sub></p>

<table><tr><td align="center"><a href="images/screenshot-03.png"><img src="images/screenshot-03.png" alt="Screenshot 03: NAT and endpoints set to None, DNS enabled, and project tags." width="900"></a></td></tr></table>

<p><sub><strong>Screenshot 03:</strong> NAT and endpoints set to None, DNS enabled, and project tags.</sub></p>

I inspected the subnet and VPC inventories after provisioning. Both subnets were available; the VPC showed the correct CIDR and DNS configuration. The later ALB subnet mapping also confirmed IGW routes for both subnets.

<table><tr><td align="center"><a href="images/screenshot-04.png"><img src="images/screenshot-04.png" alt="Screenshot 04: Two available public subnets and their CIDR blocks." width="900"></a></td></tr></table>

<p><sub><strong>Screenshot 04:</strong> Two available public subnets and their CIDR blocks.</sub></p>

<table><tr><td align="center"><a href="images/screenshot-05.png"><img src="images/screenshot-05.png" alt="Screenshot 05: Available VPC with DNS resolution enabled and account identifier masked." width="900"></a></td></tr></table>

<p><sub><strong>Screenshot 05:</strong> Available VPC with DNS resolution enabled and account identifier masked.</sub></p>

### 2.2 Security boundaries

I created separate security groups for the load balancers and the backend EC2 instances. The public listener accepted HTTP from the internet, while the web servers accepted HTTP only from the load balancer security group. SSH was limited to my IP, rather than allowing all clients to connect directly to the backends.

| Security group | Direction | Protocol / port | Source or destination |
|---|---|---|---|
| `SY-ELB-LB-SG` (`sg-082e6a58a5a00b5e2`) | Inbound | TCP 80 | `0.0.0.0/0` |
| `SY-ELB-LB-SG` | Outbound | All traffic | `0.0.0.0/0` |
| `SY-ELB-EC2-SG` (`sg-0361f876208a9cc2e`) | Inbound | TCP 22 | My IP /32 (masked in screenshot) |
| `SY-ELB-EC2-SG` | Inbound | TCP 80 | `SY-ELB-LB-SG` |
| `SY-ELB-EC2-SG` | Outbound | All traffic | `0.0.0.0/0` |

I tagged the groups with `Project=SY-AWS-Training` and purposes `LoadBalancerAccess` and `BackendServerAccess`, respectively.

<table><tr><td align="center"><a href="images/screenshot-06.png"><img src="images/screenshot-06.png" alt="Screenshot 06: Load balancer security group with public HTTP and outbound traffic." width="900"></a></td></tr></table>

<p><sub><strong>Screenshot 06:</strong> Load balancer security group with public HTTP and outbound traffic.</sub></p>

<table><tr><td align="center"><a href="images/screenshot-07.png"><img src="images/screenshot-07.png" alt="Screenshot 07: Backend security group with restricted SSH and HTTP from the load balancer security group." width="900"></a></td></tr></table>

<p><sub><strong>Screenshot 07:</strong> Backend security group with restricted SSH and HTTP from the load balancer security group.</sub></p>

<table><tr><td align="center"><a href="images/screenshot-08.png"><img src="images/screenshot-08.png" alt="Screenshot 08: Successful security group creation and both group names." width="900"></a></td></tr></table>

<p><sub><strong>Screenshot 08:</strong> Successful security group creation and both group names.</sub></p>

> [!IMPORTANT]
> **SAA-C03 EXAM CONNECTION**
>
> Security groups are stateful. The backend SG reference authorizes traffic through the load balancer rather than public HTTP directly to the EC2 address. NLB supports security groups; include one at creation if the design needs it. Public subnet placement is not equivalent to unrestricted inbound access.

> [!TIP]
> **Knowledge Check:** Why use two security groups?
>
> **Answer:** They enforce separate client-facing and backend access boundaries, enabling the backend HTTP rule to reference the load balancer SG rather than the internet.

## 03 Deploying EC2 Web Servers and a Custom AMI

### 3.1 Launching Server A and validating User Data

I launched `SY-ELB-EC2-A` in `us-east-1a` with Amazon Linux 2023 and a `t3.micro` instance type. The User Data initialized Apache and created the orange HTML page. I verified cloud-init completion, Apache's active and enabled states, the local page and HTTP 200 before creating the AMI. The original User Data text was not captured in the available launch screenshots; a reproducible equivalent is included in the reference files rather than presented as the exact original.

| Setting | Server A |
|---|---|
| Name | `SY-ELB-EC2-A` |
| Instance ID | `i-050247cb7b6a22ac4` |
| AZ | `us-east-1a` |
| Private IPv4 | `10.0.1.92` |
| Public IPv4 at initial check | `54.242.160.242` |
| Later public IPv4 | `35.174.0.80` |
| Instance type | `t3.micro` |
| OS | Amazon Linux 2023, x86_64 |
| Metadata | IMDSv2 required (instance summary) |
| Security group | `SY-ELB-EC2-SG` |
| Web content | Orange `#FF9900`; EC2 User Data |

The later public IPv4 differed from the initial value; this is consistent with an EC2 lifecycle change. The evidence does not isolate the exact operation causing that change. The private address remained the same.

<table><tr><td align="center"><a href="images/screenshot-09.png"><img src="images/screenshot-09.png" alt="Screenshot 09: Server A running as t3.micro with EC2 checks passed." width="900"></a></td></tr></table>

<p><sub><strong>Screenshot 09:</strong> Server A running as t3.micro with EC2 checks passed.</sub></p>

<table><tr><td align="center"><a href="images/screenshot-10.png"><img src="images/screenshot-10.png" alt="Screenshot 10: Server A instance details, private address and required IMDSv2." width="900"></a></td></tr></table>

<p><sub><strong>Screenshot 10:</strong> Server A instance details, private address and required IMDSv2.</sub></p>

I connected to the instance and checked its initialization and application response:

```bash
hostname
sudo cloud-init status --long
systemctl is-active httpd
systemctl is-enabled httpd
curl -I http://localhost
ls -lh /var/www/html/index.html
```

<table><tr><td align="center"><a href="images/screenshot-11.png"><img src="images/screenshot-11.png" alt="Screenshot 11: Cloud-init completed, Apache active and enabled, and localhost HTTP 200." width="900"></a></td></tr></table>

<p><sub><strong>Screenshot 11:</strong> Cloud-init completed, Apache active and enabled, and localhost HTTP 200.</sub></p>

### 3.2 Creating a reusable custom AMI

The original exercise called for configuring a second Apache web server by repeating the EC2 deployment and web server setup steps. Instead, I deliberately used the working Server A as the source of a custom AMI. Creating an image was not an Elastic Load Balancing requirement; I chose this approach to gain additional hands-on experience with AMI creation, EBS-backed snapshots and repeatable instance provisioning.

My objective was to verify whether the operating system, installed Apache package, enabled service configuration and website files would be inherited by a new instance launched from the image. This exercise also provided a practical foundation for understanding standardized machine images (often called golden images), EC2 launch templates and Auto Scaling, although I did not implement a launch template or Auto Scaling group in this lab.

I selected Server A in the EC2 inventory and chose **Actions → Image and templates → Create image**. I named the AMI `SY-ELB-WebServer-AMI` and described it as Amazon Linux 2023 with a preconfigured Apache web server. I left reboot enabled for filesystem consistency and tagged the image and snapshots together. The creation form showed an 8 GiB EBS root device and delete-on-termination enabled. I confirmed that the private AMI reached `Available` before launching another instance.

An EBS-backed AMI references snapshot data and launch configuration; it is not a running instance. Deregistering an AMI does not necessarily delete its backing snapshots.

<table><tr><td align="center"><a href="images/screenshot-12.png"><img src="images/screenshot-12.png" alt="Screenshot 12: EC2 Actions menu showing Create image." width="900"></a></td></tr></table>

<p><sub><strong>Screenshot 12:</strong> EC2 Actions menu showing Create image.</sub></p>

<table><tr><td align="center"><a href="images/screenshot-13.png"><img src="images/screenshot-13.png" alt="Screenshot 13: Custom AMI configuration, reboot option and EBS snapshot tags." width="900"></a></td></tr></table>

<p><sub><strong>Screenshot 13:</strong> Custom AMI configuration, reboot option and EBS snapshot tags.</sub></p>

<table><tr><td align="center"><a href="images/screenshot-14.png"><img src="images/screenshot-14.png" alt="Screenshot 14: Private custom AMI in Available state." width="900"></a></td></tr></table>

<p><sub><strong>Screenshot 14:</strong> Private custom AMI in Available state.</sub></p>

### 3.3 Launching and customizing Server B

I selected **My AMIs → Owned by me** and launched `SY-ELB-EC2-B` from `SY-ELB-WebServer-AMI` in the second public subnet. I chose `t3.micro`, the `sy-aws-training` key pair, enabled public IPv4 assignment, and reused `SY-ELB-EC2-SG`.

| Setting | Server B |
|---|---|
| Instance ID | `i-0f08a841f69cf0a6a` |
| Private IPv4 | `10.0.2.177` |
| Public IPv4 during tests | `184.198.168.6` |
| AZ | `us-east-1b` |
| Deployment | Custom AMI clone |
| Color | `#00BFFF` |

I verified both instances were Running with 3/3 status checks passed.

<table><tr><td align="center"><a href="images/screenshot-15.png"><img src="images/screenshot-15.png" alt="Screenshot 15: Server B launch wizard selecting the custom AMI." width="900"></a></td></tr></table>

<p><sub><strong>Screenshot 15:</strong> Server B launch wizard selecting the custom AMI.</sub></p>

<table><tr><td align="center"><a href="images/screenshot-16.png"><img src="images/screenshot-16.png" alt="Screenshot 16: Server B instance type, key pair, second subnet and existing security group." width="900"></a></td></tr></table>

<p><sub><strong>Screenshot 16:</strong> Server B instance type, key pair, second subnet and existing security group.</sub></p>

<table><tr><td align="center"><a href="images/screenshot-17.png"><img src="images/screenshot-17.png" alt="Screenshot 17: Two running EC2 instances across separate AZs with checks passed." width="900"></a></td></tr></table>

<p><sub><strong>Screenshot 17:</strong> Two running EC2 instances across separate AZs with checks passed.</sub></p>

The cloned instance already had Apache installed, active and enabled. Its copied HTML still identified Server A, proving that the software and page survived image creation and launch. I checked the package and page before altering it.

<table><tr><td align="center"><a href="images/screenshot-18.png"><img src="images/screenshot-18.png" alt="Screenshot 18: Cloned server running Apache and retaining Server A HTML before customization." width="791"></a></td></tr></table>

<p><sub><strong>Screenshot 18:</strong> Cloned server running Apache and retaining Server A HTML before customization.</sub></p>

I changed the HTML to identify the second server. The following command modified the existing file rather than reinstalling the web server:

```bash
sudo sed -i \
  -e 's/#FF9900/#00BFFF/g' \
  -e 's/Web Server A/Web Server B/g' \
  -e 's/us-east-1a/us-east-1b/g' \
  -e 's/EC2 User Data/Custom AMI Clone/g' \
  /var/www/html/index.html
hostname
grep -E 'Web Server|Availability Zone|Deployment|#00BFFF' /var/www/html/index.html
curl -I http://localhost
```

`sed -i` modifies the file in place; each `-e` supplies one replacement expression. The grep output and HTTP 200 response confirmed the blue page was present and Apache served it.

<table><tr><td align="center"><a href="images/screenshot-19.png"><img src="images/screenshot-19.png" alt="Screenshot 19: Server B customization with sed and localhost HTTP 200." width="797"></a></td></tr></table>

<p><sub><strong>Screenshot 19:</strong> Server B customization with sed and localhost HTTP 200.</sub></p>

> [!NOTE]
> **KEY TAKEAWAY**
>
> I verified that image-based deployment preserved the installed software, service configuration and website content without requiring another Apache installation. The copied Server A labels still needed to be customized for Server B. This demonstrated the distinction between reusable image content and instance-specific configuration that can be supplied separately at launch or during initialization.

> [!TIP]
> **Knowledge Check:** What is the difference between User Data and an AMI?
>
> **Answer:** User Data bootstraps an instance during initialization. A custom AMI captures a reusable machine image, reducing repetitive installation. Neither is an Auto Scaling group.

## 04 Implementing the Classic Load Balancer

### 4.1 Reviewing the updated ELB console

I navigated to **EC2 → Load Balancing → Load Balancers**. The console displayed separate tabs for Elastic Load Balancing and Elastic Load Balancing for Envoy, and a comparison view for ALB, NLB, GWLB and Envoy. The previous-generation Classic Load Balancer was available in an expandable section. I selected Classic for the first implementation rather than treating it as the preferred option for new production applications.

<table><tr><td align="center"><a href="images/screenshot-20.png"><img src="images/screenshot-20.png" alt="Screenshot 20: Updated EC2 Load balancers inventory with no load balancers." width="900"></a></td></tr></table>

<p><sub><strong>Screenshot 20:</strong> Updated EC2 Load balancers inventory with no load balancers.</sub></p>

<table><tr><td align="center"><a href="images/screenshot-21.png"><img src="images/screenshot-21.png" alt="Screenshot 21: Load balancer comparison including the Envoy offering." width="900"></a></td></tr></table>

<p><sub><strong>Screenshot 21:</strong> Load balancer comparison including the Envoy offering.</sub></p>

<table><tr><td align="center"><a href="images/screenshot-22.png"><img src="images/screenshot-22.png" alt="Screenshot 22: Classic Load Balancer listed as previous generation." width="900"></a></td></tr></table>

<p><sub><strong>Screenshot 22:</strong> Classic Load Balancer listed as previous generation.</sub></p>

<table><tr><td align="center"><a href="images/screenshot-23.png"><img src="images/screenshot-23.png" alt="Screenshot 23: Classic Load Balancer creation overview." width="900"></a></td></tr></table>

<p><sub><strong>Screenshot 23:</strong> Classic Load Balancer creation overview.</sub></p>

### 4.2 CLB network, listener and registration

I created an internet-facing `SY-ELB-CLB`, selected `SY-ELB-vpc`, enabled both public AZ subnets, and attached `SY-ELB-LB-SG`. The listener accepted HTTP on port 80 and forwarded HTTP on port 80 directly to the registered instances. Unlike ALB/NLB, CLB does not require separate target groups.

<table><tr><td align="center"><a href="images/screenshot-24.png"><img src="images/screenshot-24.png" alt="Screenshot 24: CLB name, internet-facing scheme and VPC selection." width="900"></a></td></tr></table>

<p><sub><strong>Screenshot 24:</strong> CLB name, internet-facing scheme and VPC selection.</sub></p>

<table><tr><td align="center"><a href="images/screenshot-25.png"><img src="images/screenshot-25.png" alt="Screenshot 25: Two public subnets and SY-ELB-LB-SG." width="900"></a></td></tr></table>

<p><sub><strong>Screenshot 25:</strong> Two public subnets and SY-ELB-LB-SG.</sub></p>

<table><tr><td align="center"><a href="images/screenshot-26.png"><img src="images/screenshot-26.png" alt="Screenshot 26: Classic HTTP:80 listener forwarding to instance HTTP:80." width="900"></a></td></tr></table>

<p><sub><strong>Screenshot 26:</strong> Classic HTTP:80 listener forwarding to instance HTTP:80.</sub></p>

<table><tr><td align="center"><a href="images/screenshot-27.png"><img src="images/screenshot-27.png" alt="Screenshot 27: Both running EC2 instances selected for CLB registration." width="900"></a></td></tr></table>

<p><sub><strong>Screenshot 27:</strong> Both running EC2 instances selected for CLB registration.</sub></p>

### 4.3 Health checks, attributes and creation

| Setting | Final configured value |
|---|---|
| Name / scheme | `SY-ELB-CLB` / Internet-facing |
| Listener → instance | HTTP:80 → HTTP:80 |
| Registered instances | A and B |
| Ping target | `HTTP:80/index.html` |
| Response timeout / interval | 2 s / 5 s |
| Unhealthy / healthy thresholds | 2 / 2 |
| Cross-zone load balancing | On |
| Connection draining | On, 300 s |
| Tags | `Name=SY-ELB-CLB`, `Project=SY-AWS-Training`, `Purpose=ClassicLoadBalancing` |

I reduced the healthy threshold from its earlier value of ten to two before creation. The rapid timing made controlled failures easy to observe; it is not a guaranteed ten-second recovery SLA. Connection draining allows existing requests/connections a bounded completion interval during deregistration; it is not a delay before every health-check transition.

<table><tr><td align="center"><a href="images/screenshot-28.png"><img src="images/screenshot-28.png" alt="Screenshot 28: Corrected CLB health checks with thresholds of two." width="900"></a></td></tr></table>

<p><sub><strong>Screenshot 28:</strong> Corrected CLB health checks with thresholds of two.</sub></p>

<table><tr><td align="center"><a href="images/screenshot-29.png"><img src="images/screenshot-29.png" alt="Screenshot 29: Cross-zone balancing, 300-second connection draining and tags." width="900"></a></td></tr></table>

<p><sub><strong>Screenshot 29:</strong> Cross-zone balancing, 300-second connection draining and tags.</sub></p>

<table><tr><td align="center"><a href="images/screenshot-30.png"><img src="images/screenshot-30.png" alt="Screenshot 30: CLB final configuration review." width="900"></a></td></tr></table>

<p><sub><strong>Screenshot 30:</strong> CLB final configuration review.</sub></p>

I selected Create load balancer. The success banner and `2 of 2 instances in service` confirmed the CLB had been created and both servers were eligible for traffic. Its DNS name was `SY-ELB-CLB-1631824109.us-east-1.elb.amazonaws.com`.

<table><tr><td align="center"><a href="images/screenshot-31.png"><img src="images/screenshot-31.png" alt="Screenshot 31: CLB created successfully with two instances in service." width="900"></a></td></tr></table>

<p><sub><strong>Screenshot 31:</strong> CLB created successfully with two instances in service.</sub></p>

## 05 CLB Traffic Distribution, Failure and Recovery

### 5.1 Normal traffic distribution

I opened the CLB DNS endpoint in a browser. Separate requests showed the blue B page and orange A page using the same hostname. The pages confirmed that both servers were serving the common application endpoint; they did not prove strict request-by-request alternation.

<table><tr><td align="center"><a href="images/screenshot-32.png"><img src="images/screenshot-32.png" alt="Screenshot 32: CLB DNS endpoint returning Web Server B." width="701"></a></td></tr></table>

<p><sub><strong>Screenshot 32:</strong> CLB DNS endpoint returning Web Server B.</sub></p>

<table><tr><td align="center"><a href="images/screenshot-33.png"><img src="images/screenshot-33.png" alt="Screenshot 33: Same CLB DNS endpoint returning Web Server A." width="704"></a></td></tr></table>

<p><sub><strong>Screenshot 33:</strong> Same CLB DNS endpoint returning Web Server A.</sub></p>

### 5.2 Failure injection and recovery

I connected to both instances by SSH. I used `sudo systemctl stop httpd` to simulate application service failure without stopping the EC2 instance, and `systemctl is-active httpd` to verify the service state. With A stopped and B active, the CLB endpoint served B.

<table><tr><td align="center"><a href="images/screenshot-34.png"><img src="images/screenshot-34.png" alt="Screenshot 34: Apache stopped on A; CLB endpoint still serves B." width="900"></a></td></tr></table>

<p><sub><strong>Screenshot 34:</strong> Apache stopped on A; CLB endpoint still serves B.</sub></p>

I stopped Apache on B as well. Both services were inactive and the browser returned HTTP 503. This observed response is consistent with a CLB having no healthy instance available to serve the request.

<table><tr><td align="center"><a href="images/screenshot-35.png"><img src="images/screenshot-35.png" alt="Screenshot 35: Both Apache services inactive; CLB returns HTTP 503." width="900"></a></td></tr></table>

<p><sub><strong>Screenshot 35:</strong> Both Apache services inactive; CLB returns HTTP 503.</sub></p>

I started Apache on A while B remained inactive. The same CLB endpoint recovered and returned the orange A page.

<table><tr><td align="center"><a href="images/screenshot-36.png"><img src="images/screenshot-36.png" alt="Screenshot 36: Apache restored on A while B remains inactive; CLB serves A." width="900"></a></td></tr></table>

<p><sub><strong>Screenshot 36:</strong> Apache restored on A while B remains inactive; CLB serves A.</sub></p>

I started Apache on B and confirmed both services were active and both pages were reachable. The CLB dashboard showed one in-service target in each AZ.

<table><tr><td align="center"><a href="images/screenshot-37.png"><img src="images/screenshot-37.png" alt="Screenshot 37: Both Apache services active and both pages reachable through CLB." width="900"></a></td></tr></table>

<p><sub><strong>Screenshot 37:</strong> Both Apache services active and both pages reachable through CLB.</sub></p>

<table><tr><td align="center"><a href="images/screenshot-38.png"><img src="images/screenshot-38.png" alt="Screenshot 38: CLB final status: one in-service instance per AZ." width="900"></a></td></tr></table>

<p><sub><strong>Screenshot 38:</strong> CLB final status: one in-service instance per AZ.</sub></p>

| Test | Server A | Server B | Observed CLB result |
|---|---|---|---|
| Baseline | Active | Active | A and B pages at same DNS name |
| A failure | Inactive | Active | B page |
| Both failed | Inactive | Inactive | HTTP 503 |
| A recovered | Active | Inactive | A page |
| Both recovered | Active | Active | 2/2 in service |

I deleted the CLB before beginning the ALB phase. The later ALB-only inventory and my deletion confirmation established that it was no longer present.

> [!TIP]
> **Knowledge Check:** Does EC2 Running imply Apache is healthy?
>
> **Answer:** No. The instance can remain Running while the process listening on port 80 is unavailable. ELB health checks evaluate the configured application endpoint.

## 06 Preparing ALB Target Groups and Web Paths

### 6.1 Creating the default ALB target group

I opened **EC2 → Target Groups → Create target group**. I selected Instances, named the group `SY-ALB-TG-All`, chose HTTP:80, IPv4 and HTTP1 in `SY-ELB-vpc`, then specified the application health path. Target optimizer remained off. I registered both EC2 instances on port 80.

| Health check setting | ALB target groups |
|---|---|
| Protocol / path | HTTP / `/index.html` |
| Port | Traffic port (80) |
| Healthy / unhealthy thresholds | 2 / 2 |
| Timeout / interval | 2 s / 5 s |
| Success codes | `200` |
| Target type | Instance |
| Protocol version | HTTP1 |

The group was tagged `Name=SY-ALB-TG-All`, `Project=SY-AWS-Training`, `Purpose=DefaultApplicationRouting`.

<table><tr><td align="center"><a href="images/screenshot-39.png"><img src="images/screenshot-39.png" alt="Screenshot 39: ALB target group wizard: Instances, SY-ALB-TG-All and HTTP:80." width="900"></a></td></tr></table>

<p><sub><strong>Screenshot 39:</strong> ALB target group wizard: Instances, SY-ALB-TG-All and HTTP:80.</sub></p>

<table><tr><td align="center"><a href="images/screenshot-40.png"><img src="images/screenshot-40.png" alt="Screenshot 40: IPv4, dedicated VPC, HTTP1 and /index.html health check." width="900"></a></td></tr></table>

<p><sub><strong>Screenshot 40:</strong> IPv4, dedicated VPC, HTTP1 and /index.html health check.</sub></p>

<table><tr><td align="center"><a href="images/screenshot-41.png"><img src="images/screenshot-41.png" alt="Screenshot 41: ALB health check port, thresholds, timeout, interval and success code." width="900"></a></td></tr></table>

<p><sub><strong>Screenshot 41:</strong> ALB health check port, thresholds, timeout, interval and success code.</sub></p>

<table><tr><td align="center"><a href="images/screenshot-42.png"><img src="images/screenshot-42.png" alt="Screenshot 42: Target optimizer off and default routing target group tags." width="900"></a></td></tr></table>

<p><sub><strong>Screenshot 42:</strong> Target optimizer off and default routing target group tags.</sub></p>

I selected both running instances, kept port 80, and clicked **Include as pending below**. The review screen showed both targets; I created the group and confirmed its two registrations.

<table><tr><td align="center"><a href="images/screenshot-43.png"><img src="images/screenshot-43.png" alt="Screenshot 43: Both EC2 instances selected on port 80." width="900"></a></td></tr></table>

<p><sub><strong>Screenshot 43:</strong> Both EC2 instances selected on port 80.</sub></p>

<table><tr><td align="center"><a href="images/screenshot-44.png"><img src="images/screenshot-44.png" alt="Screenshot 44: Both instances included as pending targets." width="900"></a></td></tr></table>

<p><sub><strong>Screenshot 44:</strong> Both instances included as pending targets.</sub></p>

<table><tr><td align="center"><a href="images/screenshot-45.png"><img src="images/screenshot-45.png" alt="Screenshot 45: Default target group review and registration settings." width="900"></a></td></tr></table>

<p><sub><strong>Screenshot 45:</strong> Default target group review and registration settings.</sub></p>

<table><tr><td align="center"><a href="images/screenshot-46.png"><img src="images/screenshot-46.png" alt="Screenshot 46: Created default target group with two registered but unused targets." width="900"></a></td></tr></table>

<p><sub><strong>Screenshot 46:</strong> Created default target group with two registered but unused targets.</sub></p>

At this stage the targets were marked `Unused`, not `Unhealthy`, because no load balancer listener referenced the group. The anomaly detection status did not establish health; the target health column was authoritative for routing readiness.

### 6.2 Creating the two path-specific groups

I created `SY-ALB-TG-A` with only Server A and `SY-ALB-TG-B` with only Server B, using the same protocol, VPC and health-check settings. I corrected the earlier A review's default timeout/interval/healthy threshold before submitting the final settings.

| Target group | Registered instances | Purpose |
|---|---|---|
| `SY-ALB-TG-All` | A + B | Default/root traffic |
| `SY-ALB-TG-A` | A only | `/server-a/*` |
| `SY-ALB-TG-B` | B only | `/server-b/*` |

Each instance could be registered in more than one group. A dedicated one-target group makes path routing easy to demonstrate but does not provide independent redundancy for that route.

<table><tr><td align="center"><a href="images/screenshot-47.png"><img src="images/screenshot-47.png" alt="Screenshot 47: Corrected Server A target group review with rapid health checks." width="900"></a></td></tr></table>

<p><sub><strong>Screenshot 47:</strong> Corrected Server A target group review with rapid health checks.</sub></p>

<table><tr><td align="center"><a href="images/screenshot-48.png"><img src="images/screenshot-48.png" alt="Screenshot 48: Server B target group review with matching settings." width="900"></a></td></tr></table>

<p><sub><strong>Screenshot 48:</strong> Server B target group review with matching settings.</sub></p>

<table><tr><td align="center"><a href="images/screenshot-49.png"><img src="images/screenshot-49.png" alt="Screenshot 49: All three target groups listed before ALB association." width="900"></a></td></tr></table>

<p><sub><strong>Screenshot 49:</strong> All three target groups listed before ALB association.</sub></p>

### 6.3 Creating real backend paths

ALB path matching does not automatically create a directory on Apache and, without a configured rewrite, the path is passed through unchanged. I created `/server-a/` on A and `/server-b/` on B and copied the respective existing HTML page into each directory.

**Server A:**

```bash
hostname
sudo mkdir -p /var/www/html/server-a
sudo cp /var/www/html/index.html /var/www/html/server-a/index.html
ls -l /var/www/html/server-a/
curl -I http://localhost/server-a/
```

**Server B:**

```bash
hostname
sudo mkdir -p /var/www/html/server-b
sudo cp /var/www/html/index.html /var/www/html/server-b/index.html
ls -l /var/www/html/server-b/
```

The A test returned HTTP 200. The initial B command accidentally requested `/server-b/hostname` and returned HTTP 404. This was a path error, not an ELB health failure.

<table><tr><td align="center"><a href="images/screenshot-50.png"><img src="images/screenshot-50.png" alt="Screenshot 50: Path-specific directories created; A returns 200 and mistyped B path returns 404." width="900"></a></td></tr></table>

<p><sub><strong>Screenshot 50:</strong> Path-specific directories created; A returns 200 and mistyped B path returns 404.</sub></p>

I checked the directory and file and corrected the request URL:

```bash
hostname
ls -ld /var/www/html/server-b
ls -l /var/www/html/server-b/index.html
curl -I http://localhost/index.html
curl -I http://localhost/server-b/index.html
curl -I http://localhost/server-b/
```

The screenshot shows the first corrected HTTP 200; I also confirmed the B test returned 200. Subsequent browser validation through the ALB confirmed the actual `/server-b/` path worked.

<table><tr><td align="center"><a href="images/screenshot-51.png"><img src="images/screenshot-51.png" alt="Screenshot 51: Server B path troubleshooting and corrected HTTP check." width="663"></a></td></tr></table>

<p><sub><strong>Screenshot 51:</strong> Server B path troubleshooting and corrected HTTP check.</sub></p>

## 07 Creating the Application Load Balancer

### 7.1 Creating the ALB

I chose **Create load balancer → Application Load Balancer** and named it `SY-ELB-ALB`. I selected the internet-facing IPv4 scheme, the dedicated VPC, both public subnets, and the same load balancer security group. The HTTP:80 default action forwarded to `SY-ALB-TG-All` with weight 1 (100% of default traffic), with target group stickiness off.

| Setting | Configuration |
|---|---|
| ALB name | `SY-ELB-ALB` |
| Scheme / IP | Internet-facing / IPv4 |
| Listener | HTTP:80 |
| Default action | Forward to `SY-ALB-TG-All` |
| Target group stickiness | Off |
| Tags | `Name=SY-ELB-ALB`, `Project=SY-AWS-Training`, `Purpose=ApplicationLoadBalancing` |
| Integrations | No CloudFront/WAF/Global Accelerator selected |

The subnet mapping displayed IGW route checks for both selected subnets. No TLS listener was configured; the browser's Not secure label was expected for HTTP.

<table><tr><td align="center"><a href="images/screenshot-52.png"><img src="images/screenshot-52.png" alt="Screenshot 52: ALB basic settings: internet-facing IPv4 and dedicated VPC." width="900"></a></td></tr></table>

<p><sub><strong>Screenshot 52:</strong> ALB basic settings: internet-facing IPv4 and dedicated VPC.</sub></p>

<table><tr><td align="center"><a href="images/screenshot-53.png"><img src="images/screenshot-53.png" alt="Screenshot 53: ALB subnet mapping, security group and HTTP listener." width="900"></a></td></tr></table>

<p><sub><strong>Screenshot 53:</strong> ALB subnet mapping, security group and HTTP listener.</sub></p>

<table><tr><td align="center"><a href="images/screenshot-54.png"><img src="images/screenshot-54.png" alt="Screenshot 54: Default action forwards to SY-ALB-TG-All; group stickiness off." width="900"></a></td></tr></table>

<p><sub><strong>Screenshot 54:</strong> Default action forwards to SY-ALB-TG-All; group stickiness off.</sub></p>

<table><tr><td align="center"><a href="images/screenshot-55.png"><img src="images/screenshot-55.png" alt="Screenshot 55: ALB final review and project tags." width="900"></a></td></tr></table>

<p><sub><strong>Screenshot 55:</strong> ALB final review and project tags.</sub></p>

I created the load balancer and verified `Active`, its DNS name `SY-ELB-ALB-113995947.us-east-1.elb.amazonaws.com`, and the HTTP listener. The resource map showed both default-group targets healthy. The A and B specific groups remained unassociated until their rules were added.

<table><tr><td align="center"><a href="images/screenshot-56.png"><img src="images/screenshot-56.png" alt="Screenshot 56: ALB successfully created and active with default listener." width="900"></a></td></tr></table>

<p><sub><strong>Screenshot 56:</strong> ALB successfully created and active with default listener.</sub></p>

<table><tr><td align="center"><a href="images/screenshot-57.png"><img src="images/screenshot-57.png" alt="Screenshot 57: ALB resource map with two healthy default targets." width="900"></a></td></tr></table>

<p><sub><strong>Screenshot 57:</strong> ALB resource map with two healthy default targets.</sub></p>

<table><tr><td align="center"><a href="images/screenshot-58.png"><img src="images/screenshot-58.png" alt="Screenshot 58: Only default target group associated at this stage." width="900"></a></td></tr></table>

<p><sub><strong>Screenshot 58:</strong> Only default target group associated at this stage.</sub></p>

I opened the root URL in two browser windows and observed both backend pages through the same ALB hostname. Default routing was verified before adding path-specific rules.

<table><tr><td align="center"><a href="images/screenshot-59.png"><img src="images/screenshot-59.png" alt="Screenshot 59: ALB root endpoint serving both A and B." width="900"></a></td></tr></table>

<p><sub><strong>Screenshot 59:</strong> ALB root endpoint serving both A and B.</sub></p>

## 08 ALB Path-Based Routing, Failure and Recovery

### 8.1 Configuring listener rules

I selected the HTTP:80 listener, opened **Manage rules → Add rule**, and created the A rule using a path pattern, a priority of 10 and a forward action to the A group. I repeated the process for B at priority 20. Neither rule had a URL rewrite transform; each target received the original request path.

| Evaluation order | Name | Condition | Action |
|---|---|---|---|
| 10 | `SY-ALB-Rule-A` | `/server-a/*` | `SY-ALB-TG-A` |
| 20 | `SY-ALB-Rule-B` | `/server-b/*` | `SY-ALB-TG-B` |
| Last | Default | No prior rule matches | `SY-ALB-TG-All` |

ALB evaluates lower priority numbers first; the default rule is always last. `/server-a/` matches the configured rule; `/server-a` without the trailing slash is a different path and is not included by this pattern.

<table><tr><td align="center"><a href="images/screenshot-60.png"><img src="images/screenshot-60.png" alt="Screenshot 60: Listeners and rules menu showing Add rule." width="900"></a></td></tr></table>

<p><sub><strong>Screenshot 60:</strong> Listeners and rules menu showing Add rule.</sub></p>

<table><tr><td align="center"><a href="images/screenshot-61.png"><img src="images/screenshot-61.png" alt="Screenshot 61: Server A rule review: priority 10 and /server-a/*." width="900"></a></td></tr></table>

<p><sub><strong>Screenshot 61:</strong> Server A rule review: priority 10 and /server-a/*.</sub></p>

<table><tr><td align="center"><a href="images/screenshot-62.png"><img src="images/screenshot-62.png" alt="Screenshot 62: Server A rule and default rule visible in listener inventory." width="900"></a></td></tr></table>

<p><sub><strong>Screenshot 62:</strong> Server A rule and default rule visible in listener inventory.</sub></p>

<table><tr><td align="center"><a href="images/screenshot-63.png"><img src="images/screenshot-63.png" alt="Screenshot 63: Server B rule review: priority 20 and /server-b/*." width="900"></a></td></tr></table>

<p><sub><strong>Screenshot 63:</strong> Server B rule review: priority 20 and /server-b/*.</sub></p>

<table><tr><td align="center"><a href="images/screenshot-64.png"><img src="images/screenshot-64.png" alt="Screenshot 64: All three ALB listener rules with target groups." width="900"></a></td></tr></table>

<p><sub><strong>Screenshot 64:</strong> All three ALB listener rules with target groups.</sub></p>

I verified the resource map showed three associated target groups and two unique EC2 targets, each healthy in two groups. I opened the two path-specific URLs and confirmed the correct orange and blue pages.

<table><tr><td align="center"><a href="images/screenshot-65.png"><img src="images/screenshot-65.png" alt="Screenshot 65: ALB resource map with both targets healthy in two groups each." width="900"></a></td></tr></table>

<p><sub><strong>Screenshot 65:</strong> ALB resource map with both targets healthy in two groups each.</sub></p>

<table><tr><td align="center"><a href="images/screenshot-66.png"><img src="images/screenshot-66.png" alt="Screenshot 66: Browser verification of /server-a/ and /server-b/." width="900"></a></td></tr></table>

<p><sub><strong>Screenshot 66:</strong> Browser verification of /server-a/ and /server-b/.</sub></p>

### 8.2 Failure isolation: Server A

I stopped Apache on A while keeping B active. The A-specific URL returned `502 Bad Gateway`; the B-specific URL still served B. The resource map showed A unhealthy in both A and All groups while B remained healthy. The root URL continued to serve B through the default group.

<table><tr><td align="center"><a href="images/screenshot-67.png"><img src="images/screenshot-67.png" alt="Screenshot 67: Server A Apache inactive; A path returns 502 while B path works." width="900"></a></td></tr></table>

<p><sub><strong>Screenshot 67:</strong> Server A Apache inactive; A path returns 502 while B path works.</sub></p>

<table><tr><td align="center"><a href="images/screenshot-68.png"><img src="images/screenshot-68.png" alt="Screenshot 68: Resource map showing A unhealthy in both registered groups." width="900"></a></td></tr></table>

<p><sub><strong>Screenshot 68:</strong> Resource map showing A unhealthy in both registered groups.</sub></p>

<table><tr><td align="center"><a href="images/screenshot-69.png"><img src="images/screenshot-69.png" alt="Screenshot 69: Default ALB root path serves B during A failure." width="848"></a></td></tr></table>

<p><sub><strong>Screenshot 69:</strong> Default ALB root path serves B during A failure.</sub></p>

### 8.3 Failure isolation: Server B

I restored A and stopped Apache on B. The B-specific URL returned 502 while A-specific and default root traffic served A. The resource map identified B as unhealthy in its two target groups.

<table><tr><td align="center"><a href="images/screenshot-70.png"><img src="images/screenshot-70.png" alt="Screenshot 70: Server B Apache inactive; B path returns 502 while A path works." width="900"></a></td></tr></table>

<p><sub><strong>Screenshot 70:</strong> Server B Apache inactive; B path returns 502 while A path works.</sub></p>

<table><tr><td align="center"><a href="images/screenshot-71.png"><img src="images/screenshot-71.png" alt="Screenshot 71: Default ALB root path serves A during B failure." width="848"></a></td></tr></table>

<p><sub><strong>Screenshot 71:</strong> Default ALB root path serves A during B failure.</sub></p>

<table><tr><td align="center"><a href="images/screenshot-72.png"><img src="images/screenshot-72.png" alt="Screenshot 72: Resource map showing B unhealthy in both registered groups." width="900"></a></td></tr></table>

<p><sub><strong>Screenshot 72:</strong> Resource map showing B unhealthy in both registered groups.</sub></p>

### 8.4 Recovery and architectural implications

I restarted Apache on B and confirmed both services active, both dedicated URLs working, and all target registrations healthy. A and B each appeared in two healthy groups.

<table><tr><td align="center"><a href="images/screenshot-73.png"><img src="images/screenshot-73.png" alt="Screenshot 73: Both Apache services restored and dedicated paths working." width="900"></a></td></tr></table>

<p><sub><strong>Screenshot 73:</strong> Both Apache services restored and dedicated paths working.</sub></p>

<table><tr><td align="center"><a href="images/screenshot-74.png"><img src="images/screenshot-74.png" alt="Screenshot 74: All ALB target registrations healthy after recovery." width="900"></a></td></tr></table>

<p><sub><strong>Screenshot 74:</strong> All ALB target registrations healthy after recovery.</sub></p>

| Failure scenario | `/server-a/` | `/server-b/` | Default `/` |
|---|---|---|---|
| Both active | A page | B page | A or B |
| A stopped | HTTP 502 observed | B page | B page |
| B stopped | A page | HTTP 502 observed | A page |
| Both restored | A page | B page | Both eligible |

The 502 errors were consistent with ALB attempting to connect to the unavailable backend (for example, a TCP reset). ALB can fail open when all targets in the selected group are unhealthy; it does not fall through to the default rule after a matching rule selects an unhealthy group. An exact root cause would require access logs or connection-level evidence, which I did not collect. In this lab, each path group had only one registered target.

> [!IMPORTANT]
> **SAA-C03 EXAM CONNECTION**
>
> ALB provides application-aware routing, but high availability is scoped to the selected target group. Deploy each independently important path/service across multiple AZs and register healthy equivalents in its own group.

> [!TIP]
> **Knowledge Check:** Why did the default ALB URL work even while a dedicated path returned 502?
>
> **Answer:** The default group had another healthy target. The dedicated group had only the failed instance, and a matched path does not automatically fall back to another group.

### 8.5 Removing the ALB phase

I opened the load balancer inventory, selected the ALB, chose Actions → Delete, and entered `confirm`. The subsequent target group screen showed all three groups disassociated. I selected them for deletion before moving to the NLB phase. The screenshot captures the delete action rather than a final empty target group list.

<table><tr><td align="center"><a href="images/screenshot-75.png"><img src="images/screenshot-75.png" alt="Screenshot 75: ALB delete confirmation dialog." width="900"></a></td></tr></table>

<p><sub><strong>Screenshot 75:</strong> ALB delete confirmation dialog.</sub></p>

<table><tr><td align="center"><a href="images/screenshot-76.png"><img src="images/screenshot-76.png" alt="Screenshot 76: Three disassociated ALB groups selected for deletion." width="900"></a></td></tr></table>

<p><sub><strong>Screenshot 76:</strong> Three disassociated ALB groups selected for deletion.</sub></p>

## 09 Preparing and Creating the Network Load Balancer

### 9.1 Correcting the NLB target protocol

I initially created a target group named `SY-NLB-TG-All` using HTTP:80, which was not compatible with the intended NLB TCP listener forwarding to instance targets. I corrected the configuration by creating the group with TCP:80 instead. The target group protocol is immutable after creation; choosing the right traffic protocol is essential. The incorrect configuration was superseded, and the corrected review and creation screenshots are used below.

| Setting | Corrected NLB target group |
|---|---|
| Name | `SY-NLB-TG-All` |
| Target type | Instance |
| Forwarding protocol / port | TCP:80 |
| IP type | IPv4 |
| Targets | A and B |
| Health check protocol / path | HTTP `/index.html` |
| Health port | Traffic port (80) |
| Timeout / interval | 2 s / 5 s |
| Healthy / unhealthy thresholds | 2 / 2 |
| Success codes | `200-399` |

The TCP target group forwards transport connections, but the independent HTTP health check verifies that Apache actually responds at the configured path. I confirmed successful creation and two registered targets. `Unused` was expected before association.

<table><tr><td align="center"><a href="images/screenshot-77.png"><img src="images/screenshot-77.png" alt="Screenshot 77: Corrected NLB group review: TCP:80 with HTTP health checks." width="900"></a></td></tr></table>

<p><sub><strong>Screenshot 77:</strong> Corrected NLB group review: TCP:80 with HTTP health checks.</sub></p>

<table><tr><td align="center"><a href="images/screenshot-78.png"><img src="images/screenshot-78.png" alt="Screenshot 78: NLB target group successfully created with both instances registered." width="900"></a></td></tr></table>

<p><sub><strong>Screenshot 78:</strong> NLB target group successfully created with both instances registered.</sub></p>

### 9.2 Creating the Network Load Balancer

I chose **Network Load Balancer** and created `SY-ELB-NLB` with internet-facing IPv4 addressing, both public subnets, the existing load balancer SG and TCP:80 forwarding to `SY-NLB-TG-All`. AWS assigned its public IPv4 addresses; I did not allocate customer Elastic IPs in this implementation.

| Setting | Value |
|---|---|
| Name | `SY-ELB-NLB` |
| Scheme / IP | Internet-facing / IPv4 |
| VPC and AZs | `SY-ELB-vpc`, `us-east-1a`, `us-east-1b` |
| Listener | TCP:80 |
| Target group | `SY-NLB-TG-All` |
| Cross-zone at creation | Off (later verified in Attributes) |
| Tags | `Name=SY-ELB-NLB`, `Project=SY-AWS-Training`, `Purpose=NetworkLoadBalancing` |

The creation screen also displayed an mTLS feature notification. No TLS or mTLS listener was implemented; the listener remained TCP:80.

<table><tr><td align="center"><a href="images/screenshot-79.png"><img src="images/screenshot-79.png" alt="Screenshot 79: Network Load Balancer creation overview and flow routing." width="900"></a></td></tr></table>

<p><sub><strong>Screenshot 79:</strong> Network Load Balancer creation overview and flow routing.</sub></p>

<table><tr><td align="center"><a href="images/screenshot-80.png"><img src="images/screenshot-80.png" alt="Screenshot 80: NLB final review: internet-facing IPv4, two AZs and TCP:80." width="900"></a></td></tr></table>

<p><sub><strong>Screenshot 80:</strong> NLB final review: internet-facing IPv4, two AZs and TCP:80.</sub></p>

<table><tr><td align="center"><a href="images/screenshot-81.png"><img src="images/screenshot-81.png" alt="Screenshot 81: NLB created; provisioning and listener forwarding to TCP group." width="900"></a></td></tr></table>

<p><sub><strong>Screenshot 81:</strong> NLB created; provisioning and listener forwarding to TCP group.</sub></p>

The NLB transitioned from Provisioning to Active. Its initial resource map showed pending health checks; the network mapping confirmed the two AZs and AWS-assigned IPv4 addresses. Active load balancer status is distinct from healthy targets.

<table><tr><td align="center"><a href="images/screenshot-82.png"><img src="images/screenshot-82.png" alt="Screenshot 82: NLB active; initial target health checks in progress." width="900"></a></td></tr></table>

<p><sub><strong>Screenshot 82:</strong> NLB active; initial target health checks in progress.</sub></p>

<table><tr><td align="center"><a href="images/screenshot-83.png"><img src="images/screenshot-83.png" alt="Screenshot 83: Network mapping with AWS-assigned IPv4 addresses in both AZs." width="900"></a></td></tr></table>

<p><sub><strong>Screenshot 83:</strong> Network mapping with AWS-assigned IPv4 addresses in both AZs.</sub></p>

## 10 NLB Zonal Routing and DNS Failover

### 10.1 Resolving the regional and zonal DNS names

The NLB provided the DNS name `SY-ELB-NLB-e1acf96b8d9d64c8.elb.us-east-1.amazonaws.com`. I resolved the regional hostname and then prefixed the AZ names to resolve each zonal hostname individually.

```powershell
nslookup SY-ELB-NLB-e1acf96b8d9d64c8.elb.us-east-1.amazonaws.com
nslookup us-east-1a.SY-ELB-NLB-e1acf96b8d9d64c8.elb.us-east-1.amazonaws.com
nslookup us-east-1b.SY-ELB-NLB-e1acf96b8d9d64c8.elb.us-east-1.amazonaws.com
```

| Zonal node | AWS-assigned public IPv4 | Baseline target (cross-zone off) |
|---|---|---|
| `us-east-1a` | `184.198.228.150` | A |
| `us-east-1b` | `100.31.35.25` | B |

The regional name returned both addresses. Each zonal lookup returned the corresponding single address. These NLB addresses were distinct from the EC2 public IPv4 addresses.

<table><tr><td align="center"><a href="images/screenshot-84.png"><img src="images/screenshot-84.png" alt="Screenshot 84: Regional and zonal DNS lookups showing two NLB IP addresses." width="900"></a></td></tr></table>

<p><sub><strong>Screenshot 84:</strong> Regional and zonal DNS lookups showing two NLB IP addresses.</sub></p>

I opened both NLB public addresses in separate browser windows. With cross-zone off, the A-zone IP displayed the orange A page and the B-zone IP displayed the blue B page. The resource map showed two healthy targets and the Attributes tab confirmed cross-zone load balancing Off.

<table><tr><td align="center"><a href="images/screenshot-85.png"><img src="images/screenshot-85.png" alt="Screenshot 85: Direct zonal IP browser test returns local Server A and Server B." width="900"></a></td></tr></table>

<p><sub><strong>Screenshot 85:</strong> Direct zonal IP browser test returns local Server A and Server B.</sub></p>

<table><tr><td align="center"><a href="images/screenshot-86.png"><img src="images/screenshot-86.png" alt="Screenshot 86: NLB resource map with two healthy targets." width="900"></a></td></tr></table>

<p><sub><strong>Screenshot 86:</strong> NLB resource map with two healthy targets.</sub></p>

<table><tr><td align="center"><a href="images/screenshot-87.png"><img src="images/screenshot-87.png" alt="Screenshot 87: NLB cross-zone load balancing initially off." width="900"></a></td></tr></table>

<p><sub><strong>Screenshot 87:</strong> NLB cross-zone load balancing initially off.</sub></p>

### 10.2 Zonal service failure with cross-zone disabled

I stopped Apache on A, confirmed it was inactive and B active, and tested the two node IPs again. Direct access to `184.198.228.150` returned `ERR_CONNECTION_RESET`, whereas `100.31.35.25` continued to display B. A TCP reset is a transport-level failure rather than an HTTP 502/503 response from NLB.

<table><tr><td align="center"><a href="images/screenshot-88.png"><img src="images/screenshot-88.png" alt="Screenshot 88: A service stopped: A zonal IP reset while B zonal IP works." width="900"></a></td></tr></table>

<p><sub><strong>Screenshot 88:</strong> A service stopped: A zonal IP reset while B zonal IP works.</sub></p>

I flushed the Windows DNS resolver cache and queried the regional NLB name again:

```powershell
ipconfig /flushdns
nslookup SY-ELB-NLB-e1acf96b8d9d64c8.elb.us-east-1.amazonaws.com
```

The result contained only `100.31.35.25`. The resource map showed A unhealthy and B healthy. This was consistent with NLB DNS failover removing an unhealthy zonal address when cross-zone routing was disabled. DNS clients using the regional hostname could resolve the remaining address; a client hard-coded to the removed IP could not benefit from that DNS change. Resolver caching and TTL mean transitions need not be instantaneous.

<table><tr><td align="center"><a href="images/screenshot-89.png"><img src="images/screenshot-89.png" alt="Screenshot 89: DNS lookup returns only B IP after A failure." width="775"></a></td></tr></table>

<p><sub><strong>Screenshot 89:</strong> DNS lookup returns only B IP after A failure.</sub></p>

<table><tr><td align="center"><a href="images/screenshot-90.png"><img src="images/screenshot-90.png" alt="Screenshot 90: Resource map confirms A unhealthy and B healthy." width="900"></a></td></tr></table>

<p><sub><strong>Screenshot 90:</strong> Resource map confirms A unhealthy and B healthy.</sub></p>

> [!IMPORTANT]
> **SAA-C03 EXAM CONNECTION**
>
> NLB can expose a static IPv4 address per enabled AZ and can use an Elastic IP per AZ for internet-facing deployments. AWS-assigned NLB addresses are not the same thing as customer-owned Elastic IP allocations. DNS failover and cross-zone routing solve different problems.

## 11 NLB Cross-Zone Routing and Connection Distribution

### 11.1 Enabling cross-zone load balancing

While A remained unhealthy, I opened **Attributes → Edit** and selected **Enable cross-zone load balancing**. I retained the default `Any Availability Zone` client routing policy and left ARC zonal shift disabled. The saved Attributes view confirmed On. The target group can override the load balancer setting, but the observed traffic confirmed cross-zone routing was effective in this exercise.

<table><tr><td align="center"><a href="images/screenshot-91.png"><img src="images/screenshot-91.png" alt="Screenshot 91: Cross-zone load balancing enabled in NLB attributes." width="900"></a></td></tr></table>

<p><sub><strong>Screenshot 91:</strong> Cross-zone load balancing enabled in NLB attributes.</sub></p>

<table><tr><td align="center"><a href="images/screenshot-92.png"><img src="images/screenshot-92.png" alt="Screenshot 92: Saved NLB cross-zone load balancing On." width="900"></a></td></tr></table>

<p><sub><strong>Screenshot 92:</strong> Saved NLB cross-zone load balancing On.</sub></p>

### 11.2 Failure tests after enabling cross-zone routing

With Apache on A still inactive and B active, both NLB IP addresses now returned Web Server B. This demonstrated that the A-zone node could forward new connections to the healthy B target in a different AZ.

<table><tr><td align="center"><a href="images/screenshot-93.png"><img src="images/screenshot-93.png" alt="Screenshot 93: A inactive; both NLB IPs now return Server B." width="900"></a></td></tr></table>

<p><sub><strong>Screenshot 93:</strong> A inactive; both NLB IPs now return Server B.</sub></p>

I flushed DNS and queried the regional hostname again. Both NLB IPs were returned even though the resource map continued to show A unhealthy and B healthy. The healthy backend pool was available across the enabled zones.

<table><tr><td align="center"><a href="images/screenshot-94.png"><img src="images/screenshot-94.png" alt="Screenshot 94: DNS lookup returns both IPs with cross-zone enabled." width="785"></a></td></tr></table>

<p><sub><strong>Screenshot 94:</strong> DNS lookup returns both IPs with cross-zone enabled.</sub></p>

<table><tr><td align="center"><a href="images/screenshot-95.png"><img src="images/screenshot-95.png" alt="Screenshot 95: Resource map confirms A unhealthy while B remains healthy." width="900"></a></td></tr></table>

<p><sub><strong>Screenshot 95:</strong> Resource map confirms A unhealthy while B remains healthy.</sub></p>

I reversed the failure: started Apache on A and stopped it on B. Both NLB IPs returned the orange A page. The resource map confirmed A healthy and B unhealthy; DNS still returned both zonal addresses.

<table><tr><td align="center"><a href="images/screenshot-96.png"><img src="images/screenshot-96.png" alt="Screenshot 96: B inactive; both NLB IPs now return Server A." width="900"></a></td></tr></table>

<p><sub><strong>Screenshot 96:</strong> B inactive; both NLB IPs now return Server A.</sub></p>

<table><tr><td align="center"><a href="images/screenshot-97.png"><img src="images/screenshot-97.png" alt="Screenshot 97: Resource map confirms A healthy and B unhealthy." width="898"></a></td></tr></table>

<p><sub><strong>Screenshot 97:</strong> Resource map confirms A healthy and B unhealthy.</sub></p>

<table><tr><td align="center"><a href="images/screenshot-98.png"><img src="images/screenshot-98.png" alt="Screenshot 98: DNS lookup continues returning both NLB IPs." width="781"></a></td></tr></table>

<p><sub><strong>Screenshot 98:</strong> DNS lookup continues returning both NLB IPs.</sub></p>

| Cross-zone | A Apache | B Apache | A-zone IP | B-zone IP | Regional DNS observation |
|---|---|---|---|---|---|
| Off | Active | Active | A | B | Both IPs |
| Off | Inactive | Active | Connection reset | B | B IP only |
| On | Inactive | Active | B | B | Both IPs |
| On | Active | Inactive | A | A | Both IPs |
| On | Active | Active | A or B | A or B | Both eligible |

The final line describes the observed connection distribution with both Apache services active. Both targets being active does not guarantee equal request counts over a small sample. Cross-zone data transfer charges can apply.

### 11.3 Quantifying normal cross-zone traffic distribution

After restoring both services I generated 20 independent `curl.exe` requests to each NLB IP using Windows PowerShell. Each invocation opened a separate client TCP connection and selected the backend-identifying `<h2>` line. This was a functional distribution test, not a throughput or latency benchmark.

```powershell
$IPs = @("184.198.228.150", "100.31.35.25")
foreach ($IP in $IPs) {
    Write-Host "`nTesting NLB endpoint: $IP" -ForegroundColor Cyan
    1..20 | ForEach-Object {
        $Result = curl.exe -s --max-time 5 "http://$IP/" |
            Select-String "Web Server [AB]"
        Write-Host "Request $_ : $Result"
    }
}
```

I counted all 40 returned server labels from the captured output. No request line lacked a backend label. The command did not independently log status codes or latency, so the result is a count of backend-identifying responses, not a measured HTTP success-rate SLA.

| Endpoint | Server A | Server B | Total | A share | B share |
|---|---:|---:|---:|---:|---:|
| `184.198.228.150` | 13 | 7 | 20 | 65% | 35% |
| `100.31.35.25` | 7 | 13 | 20 | 35% | 65% |
| **Combined** | **20** | **20** | **40** | **50%** | **50%** |

<p align="center"><img src="images/nlb-distribution.svg" alt="Observed NLB test: 13 A and 7 B at first IP, 7 A and 13 B at second IP; 20 each overall" width="850"></p>

The overall sample happened to be evenly split, although individual nodes were not. NLB uses a flow hash for TCP target selection based on connection attributes, including source/destination addresses and ports, protocol and TCP sequence number. A TCP connection remains associated with the selected target while established. Browser connection reuse can therefore produce repeated results. No strict alternation or guaranteed 50/50 distribution was expected.

<table><tr><td align="center"><a href="images/screenshot-99.png"><img src="images/screenshot-99.png" alt="Screenshot 99: Forty independent curl requests with both targets represented at each IP." width="593"></a></td></tr></table>

<p><sub><strong>Screenshot 99:</strong> Forty independent curl requests with both targets represented at each IP.</sub></p>

I then verified both Apache services were active and captured the browser results. Across repeated visits the two node IPs returned A/B, B/B, B/A and A/A combinations, providing visual evidence that either healthy backend could be selected through either zonal IP.

<table><tr><td align="center"><a href="images/screenshot-100.png"><img src="images/screenshot-100.png" alt="Screenshot 100: Both Apache services active; A and B returned via their respective zonal IPs." width="900"></a></td></tr></table>

<p><sub><strong>Screenshot 100:</strong> Both Apache services active; A and B returned via their respective zonal IPs.</sub></p>

<table><tr><td align="center"><a href="images/screenshot-101.png"><img src="images/screenshot-101.png" alt="Screenshot 101: Both NLB IPs return Server B while both Apache services are active." width="900"></a></td></tr></table>

<p><sub><strong>Screenshot 101:</strong> Both NLB IPs return Server B while both Apache services are active.</sub></p>

<table><tr><td align="center"><a href="images/screenshot-102.png"><img src="images/screenshot-102.png" alt="Screenshot 102: Both NLB IPs return targets in the opposite Availability Zones." width="900"></a></td></tr></table>

<p><sub><strong>Screenshot 102:</strong> Both NLB IPs return targets in the opposite Availability Zones.</sub></p>

<table><tr><td align="center"><a href="images/screenshot-103.png"><img src="images/screenshot-103.png" alt="Screenshot 103: Both NLB IPs return Server A while both Apache services are active." width="900"></a></td></tr></table>

<p><sub><strong>Screenshot 103:</strong> Both NLB IPs return Server A while both Apache services are active.</sub></p>

> [!IMPORTANT]
> **SAA-C03 EXAM CONNECTION**
>
> Cross-zone load balancing changes which targets each node can select. It is useful during normal operation as well as failure recovery. DNS failover removes an unsuitable address from DNS answers; cross-zone routing can allow that node to continue serving using healthy targets in another AZ.

> [!TIP]
> **Knowledge Check:** Why did both IPs sometimes return the same backend?
>
> **Answer:** Each connection is independently assigned from the healthy pool. Flow hashing and client connection reuse do not guarantee alternating or evenly split responses over a small sample.

## 12 Resource Cleanup and Final State

### 12.1 Final verified resource state

| Resource | Last observed / confirmed state |
|---|---|
| `SY-ELB-CLB` | Deleted, confirmed by user and later inventory |
| `SY-ELB-ALB` | Removed; subsequent NLB-only inventory confirms no ALB remained |
| `SY-ALB-TG-A`, `SY-ALB-TG-B`, `SY-ALB-TG-All` | Selected for deletion after disassociation; final empty inventory not independently captured |
| `SY-ELB-NLB` | Active during final NLB tests; deletion not verified |
| `SY-NLB-TG-All` | Associated with NLB; both services restored at final browser checkpoint |
| `SY-ELB-EC2-A` and `SY-ELB-EC2-B` | Apache active on both at final checkpoint; termination not verified |
| `SY-ELB-WebServer-AMI` and backing snapshot(s) | Created; deregistration/deletion not verified |
| `SY-ELB-vpc`, both subnets, routes, IGW, two SGs | Used through NLB phase; teardown not verified |
| `sy-aws-training` key pair | Used for SSH; do not delete without checking other uses |

> [!WARNING]
> The final screenshots are functional verification, not deletion evidence. Load balancers, public IPv4 addresses, running EC2, EBS volumes and retained snapshots can continue generating charges. Do not assume cleanup was performed.

### 12.2 Recommended cleanup sequence (not yet verified)

1. Delete `SY-ELB-NLB` in EC2 → Load balancers and confirm it no longer appears.
2. Delete the now-unassociated `SY-NLB-TG-All`; check whether any old ALB groups remain and remove only those dedicated to this lab.
3. Terminate the two lab EC2 instances after confirming they are not required for another activity. Verify any separately retained EBS volumes.
4. If the AMI is not needed for future work, deregister `SY-ELB-WebServer-AMI` and remove only its associated snapshots after checking dependencies; do not remove other AMIs or snapshots.
5. Delete the lab backend security group before deleting the referenced LB security group, after ENIs are gone.
6. If the dedicated VPC is not needed for another exercise, delete it and its dependent networking components; verify no ENIs or unintended public IPv4 allocations remain. Preserve unrelated infrastructure and the reused SSH key pair.
7. Check EC2/EBS, Load balancers, Target groups, AMIs, Snapshots, Public IP Insights and the billing dashboard for remaining resources and cost.

Stopping EC2 is not equivalent to terminating it. EBS storage and retained snapshots remain billable. Deletion of a load balancer does not delete its EC2 targets, target groups or custom AMI.

## 13 SAA-C03 Review and Production Design

### 13.1 Exam-focused comparison

| Requirement | Preferred approach |
|---|---|
| Path or host routing for HTTP applications | ALB |
| Transport-level routing, static zonal addresses | NLB |
| Legacy instance-based load balancing | CLB (migration candidate) |
| Transparent fleet of security appliances | GWLB |
| Auto-replace failed instances and scale capacity | EC2 Auto Scaling integrated with ELB |
| Global DNS policy | Amazon Route 53, separate from ELB |
| Fixed global anycast entry points | AWS Global Accelerator, separate from NLB zonal IPs |

### 13.2 Observed troubleshooting and corrections

| Observation | Diagnosis / correction |
|---|---|
| Custom AMI instance displayed Server A labels | Expected copied filesystem; updated labels and CSS using `sed -i` |
| CLB healthy threshold initially 10 | Corrected to 2 before creating the CLB |
| ALB target group displayed Unused | Associate with listener rule and enable target AZs; not proof of application failure |
| A-specific group review used slower defaults | Corrected threshold, timeout and interval to match other ALB groups |
| B local path returned HTTP 404 | Incorrect `/server-b/hostname` URL; tested actual directory/index path |
| ALB path returned 502 when its sole backend was stopped | No healthy alternative in that selected group; root group continued via surviving backend |
| NLB target group initially HTTP:80 | Recreated as TCP:80, retained HTTP health checks |
| NLB zonal IP reset with cross-zone off | Local backend unavailable; regional DNS returned remaining zone address |
| Both NLB IPs served surviving backend after enabling cross-zone | Effective cross-zone routing; DNS returned both node IPs |
| Uneven per-IP response distribution | Expected TCP flow-hash selection, not strict round robin |

### 13.3 Production improvements

For a real application I would place application instances in private subnets and expose only the load balancer in public subnets, use ACM-managed HTTPS certificates, restrict administration through Systems Manager or controlled private access, and apply least-privilege security groups. For ALB, each production path should have redundant backend capacity across AZs. For NLB, evaluate whether cross-zone resilience and capacity balancing justify cross-AZ charges and verify target-group overrides and DNS/routing failover thresholds.

I would add an EC2 Auto Scaling group using a launch template and validated AMI, define readiness checks that represent critical application dependencies, and monitor CloudWatch healthy/unhealthy host counts, latency, error codes, NLB TCP resets and connection metrics. Access logs and health check logs where supported would improve diagnosis. Logging, WAF, TLS, Auto Scaling and alerting are recommendations, not features implemented here.

The training tests deliberately stopped Apache, not an entire AZ. They demonstrate application failure and target health behavior rather than a full AZ outage, disaster recovery RTO/RPO or guaranteed zero-downtime service.

> [!TIP]
> **Knowledge Check:** Can an NLB perform HTTP path-based routing merely because its health check uses HTTP?
>
> **Answer:** No. The health-check protocol does not change the Layer 4 TCP listener and target forwarding model. Use an ALB for HTTP path conditions.

## 14 AWS Cost Estimate — Monthly Usage Scenario

The following is a **hypothetical 730-hour monthly scenario**, not my AWS bill. It assumes two Linux `t3.micro` instances, two 8 GiB gp3 root volumes (B volume size is a modeling assumption), four in-use public IPv4 addresses (two EC2 + two load balancer nodes), and one load balancer running continuously. Actual usage was sequential and much shorter. Current published US East (N. Virginia) example rates are used; Free Tier/credits, taxes, traffic out, snapshot storage, cross-AZ transfer, extra capacity and CPU surplus charges are excluded.

| Common component | Calculation | Monthly USD |
|---|---|---:|
| 2 × t3.micro | 2 × 730 × $0.0104 | $15.18 |
| 2 × 8 GiB gp3 | 16 × $0.08 | $1.28 |
| 4 public IPv4 addresses | 4 × 730 × $0.005 | $14.60 |
| Common subtotal | | $31.06 |

| Alternative (not concurrent) | LB hours | Usage assumption | Total including common subtotal |
|---|---:|---:|---:|
| CLB | 730 × $0.025 = $18.25 | 100 GB × $0.008 = $0.80 | $50.11 |
| ALB | 730 × $0.0225 = $16.43 | 730 LCU-hours × $0.008 = $5.84 | $53.33 |
| NLB | 730 × $0.0225 = $16.43 | 730 NLCU-hours × $0.006 = $4.38 | $51.87 |

Totals calculated from unrounded values then rounded to cents; differences of one cent can occur if displayed subtotals are added. ALB and NLB charge capacity based on the dominant metered dimension, not simply on the number of requests. One LCU/NLCU per hour is illustrative. Snapshot storage, public data transfer, cross-zone NLB transfer and surplus T3 CPU credits may change the result. A full month of all three load balancers would cost more; I deployed them in separate phases.

> [!CAUTION]
> AWS credits and free usage depend on account eligibility and current program terms. Do not treat the lab as automatically free. Use the [AWS Pricing Calculator](https://calculator.aws/) with actual traffic, runtime and data transfer assumptions.

Pricing references: [ELB](https://aws.amazon.com/elasticloadbalancing/pricing/), [EC2 T3](https://aws.amazon.com/ec2/instance-types/t3/), [EBS](https://aws.amazon.com/ebs/pricing/), and [VPC public IPv4](https://aws.amazon.com/vpc/pricing/).

## 15 Results, Technical Competencies and Skills Matrix

I successfully configured three distinct load balancer models against the same two-AZ Apache infrastructure. I verified CLB direct registration, ALB content routing with independent target groups, and NLB transport routing with distinct zonal IP addresses. The controlled Apache failures showed that load balancer health, target group scope, DNS failover and cross-zone routing determine different aspects of service availability.

The most informative NLB result was that both node IPs were usable when only one server remained healthy after cross-zone balancing was enabled. After recovery, my 40-request test confirmed both backend identities at both IPs, with an aggregate 20/20 split. This result was limited to a small functional sample and did not prove performance, SLA, or equal long-term traffic distribution.

### Technical competencies and skills matrix

| Competency | Demonstrated work |
|---|---|
| Amazon VPC | Dedicated CIDR, multi-AZ public subnets, DNS and IGW-backed routing |
| Network security | Separate load balancer and backend SGs; restricted SSH and SG references |
| EC2 and Linux | User Data, cloud-init checks, Apache package/service checks, SSH |
| AMI lifecycle | EBS-backed image creation and clone launch |
| Classic Load Balancer | HTTP listener, direct registration, health checks and connection draining |
| Application Load Balancer | Three groups, default action, priority rules and path routing |
| Network Load Balancer | TCP target group, HTTP health checks, static zonal addresses and DNS |
| Reliability testing | Controlled service interruption, failover observations and restoration |
| Troubleshooting | 404 path error, incompatible target protocol, 502/503 and TCP resets |
| Windows PowerShell | DNS lookup, cache flush, scripted connection sampling |
| Operational practices | Tags, staged deletion, remaining cost/cleanup inventory |

**Final technical reflection:** A multi-AZ load balancer is only one part of a resilient workload. The application must maintain enough healthy equivalent targets for each traffic class. DNS, connection selection, path routing and health probes are separate mechanisms that need to be tested individually.

## 16 Consolidated Command Reference

### 16.1 Linux validation and service control

Commands used during the activity:

```bash
hostname
sudo cloud-init status --long
rpm -q httpd
systemctl is-active httpd
systemctl is-enabled httpd
curl -I http://localhost
ls -lh /var/www/html/index.html
grep -E 'Web Server|Availability Zone|Deployment|#FF9900' /var/www/html/index.html
sudo systemctl stop httpd
systemctl is-active httpd
sudo systemctl start httpd
systemctl is-active httpd
```

### 16.2 Client and DNS commands

```powershell
nslookup SY-ELB-NLB-e1acf96b8d9d64c8.elb.us-east-1.amazonaws.com
nslookup us-east-1a.SY-ELB-NLB-e1acf96b8d9d64c8.elb.us-east-1.amazonaws.com
nslookup us-east-1b.SY-ELB-NLB-e1acf96b8d9d64c8.elb.us-east-1.amazonaws.com
ipconfig /flushdns
```

The original `sed` replacements, path setup and 40-request PowerShell loop are presented in their respective chapters. For repeatability, the repository includes these supporting files:

- [Equivalent Server A bootstrap](scripts/server-a-user-data.sh) — reconstructed example, not claimed to be the original script.
- [Server B customization](scripts/customize-server-b.sh) — observed substitutions with verification commands.
- [Create backend paths](scripts/create-paths.sh) — parameterized repeatable variant of the observed commands.
- [NLB connection test](scripts/test-nlb-distribution.ps1) — captured test with replaceable endpoints.
- [Observed response data](data/nlb-observed-responses.csv) — transcribed backend labels from the screenshot.

Historical resource names/IPs are retained for understanding, but a future deployment receives new IDs and addresses. Replace them with resources from the new lab before running client tests.

## 17 AWS Documentation

- [Elastic Load Balancing concepts and how it works](https://docs.aws.amazon.com/elasticloadbalancing/latest/userguide/how-elastic-load-balancing-works.html)
- [CLB health checks](https://docs.aws.amazon.com/elasticloadbalancing/latest/classic/elb-healthchecks.html) and [CLB HTTP errors](https://docs.aws.amazon.com/elasticloadbalancing/latest/classic/ts-elb-error-message.html)
- [ALB listener rules](https://docs.aws.amazon.com/elasticloadbalancing/latest/application/listener-rules.html) and [path conditions](https://docs.aws.amazon.com/elasticloadbalancing/latest/application/rule-condition-types.html)
- [ALB target health checks](https://docs.aws.amazon.com/elasticloadbalancing/latest/application/target-group-health-checks.html) and [ALB troubleshooting](https://docs.aws.amazon.com/elasticloadbalancing/latest/application/load-balancer-troubleshooting.html)
- [Network Load Balancer overview](https://docs.aws.amazon.com/elasticloadbalancing/latest/network/introduction.html)
- [NLB health checks](https://docs.aws.amazon.com/elasticloadbalancing/latest/network/target-group-health-checks.html), [target groups](https://docs.aws.amazon.com/elasticloadbalancing/latest/network/load-balancer-target-groups.html), and [load balancer attributes](https://docs.aws.amazon.com/elasticloadbalancing/latest/network/edit-load-balancer-attributes.html)
- [Elastic Load Balancing pricing](https://aws.amazon.com/elasticloadbalancing/pricing/)

---

**AWS Training by SRKN | Cloud Engineering Portfolio | AWS Solutions Architect – Associate (SAA-C03)**

