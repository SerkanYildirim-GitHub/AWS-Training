<p align="center"><img src="../../assets/amazon-efs-banner.svg" alt="AWS Training by SRKN — Amazon Elastic File System (EFS)" width="850"></p>

# Amazon Elastic File System (EFS)
**SHARED FILE STORAGE / NFS / TLS / MULTI-AZ / EC2**

I implemented a Regional Amazon EFS file system and connected two Amazon Linux 2023 EC2 instances in separate Availability Zones. I reused the network from [Network Access Control Lists](../Lab21-Network-ACLs/Network-ACLs.md) and [NAT Gateway](../Lab22-NAT-Gateway/NAT-Gateway.md), previously monitored in [VPC Flow Logs](../Lab23-VPC-Flow-Logs/VPC-Flow-Logs.md). I restricted NFS access to the EC2 security group, enabled encryption at rest, and enforced encryption in transit.

I mounted the same file system on both clients, created files from one instance, read and modified them from the other, and verified the changes on the first. This demonstrates shared file storage without manual replication. I also resolved an omitted public IPv4 setting on the second client without replacing the instance.

---

## Contents

- [01 Purpose and core concepts](#01-purpose-and-core-concepts)
- [02 Network and access controls](#02-network-and-access-controls)
- [03 Creating the Regional file system](#03-creating-the-regional-file-system)
- [04 Preparing EC2 clients](#04-preparing-ec2-clients)
- [05 Mounting and writing from Instance A](#05-mounting-and-writing-from-instance-a)
- [06 Cross-AZ access and bidirectional verification](#06-cross-az-access-and-bidirectional-verification)
- [07 Cleanup and final state](#07-cleanup-and-final-state)
- [08 Exam review and production considerations](#08-exam-review-and-production-considerations)
- [09 Cost estimate](#09-cost-estimate)
- [10 Technical competencies and references](#10-technical-competencies-and-references)

---

## Architecture Highlight

The architecture below represents the implemented environment before consolidated cleanup. The EC2 instances, EFS and training VPC were subsequently deleted.

```mermaid
flowchart TB
 subgraph VPC[SY-NACL-VPC 10.0.0.0/16]
  subgraph A[us-east-1a Public-A]
   CA[EC2 A 10.0.0.31] <-->|TLS NFS 2049| MA[Mount target 10.0.0.158]
  end
  subgraph B[us-east-1b Public-B]
   CB[EC2 B 10.0.1.138] <-->|TLS NFS 2049| MB[Mount target 10.0.1.8]
  end
  MA --- EFS[SY-EFS-Shared Regional]
  MB --- EFS
 end
 EFS --- KMS[AWS managed EFS key]
```

<p align="center"><img src="images/efs-architecture.svg" alt="Regional EFS — implemented design" width="850"></p>

*Both clients used a common namespace; local-AZ mount targets were the intended DNS paths. The individual remote connections were not independently packet-traced.*

## 01 Purpose and core concepts

Amazon EFS is managed elastic file storage for Linux workloads using NFS. A file system can be mounted by multiple clients concurrently. Regional EFS stores data redundantly across Availability Zones, while One Zone stores data in a single AZ. An EFS mount target provides a network endpoint; it is not a separate copy of the file system. Elastic throughput automatically adjusts to demand, while storage grows and shrinks as files are added or removed.

| Industry | Practical application |
|---|---|
| Web applications | Shared application assets and content across compute instances |
| Media | Shared production files for Linux processing workloads |
| Software engineering | Build artifacts and shared development directories |
| Analytics / ML | Datasets accessed by multiple compute workers |
| Enterprise applications | Shared directories requiring POSIX semantics |

| Storage service | Model | Typical use |
|---|---|---|
| EBS | Block storage, usually one instance in one AZ | Boot disks, databases; limited Multi-Attach exceptions |
| EFS | Shared NFS file storage | Multiple Linux clients, shared filesystem namespace |
| S3 | Object storage accessed via APIs | Object archives, static assets, data lakes |

> [!IMPORTANT]
> **SAA-C03 EXAM CONNECTION:** Regional EFS is appropriate when Linux instances in multiple AZs need concurrent access to the same POSIX-style files. Do not confuse EFS with EBS volumes or S3 objects.

### Knowledge check
**Question:** Do two EFS mount targets create two independent file systems?  
**Answer:** No.  
**Reason:** They are network entry points to the same Regional file system.

## 02 Network and access controls

I enabled DNS hostnames on the existing VPC and retained DNS resolution. The EFS DNS naming mechanism requires the VPC DNS configuration and an appropriate mount target. The existing subnets and routing were reused rather than creating a second network.

| Resource | Actual configuration |
|---|---|
| Region | us-east-1 |
| VPC | SY-NACL-VPC (`vpc-0724fd3754cd1cdc4`) |
| VPC CIDR | 10.0.0.0/16 |
| Public-A | `subnet-0a911c1d30df54359`, 10.0.0.0/24 |
| Public-B | `subnet-0bb38962450cfc7ab`, 10.0.1.0/24 |
| DNS hostnames / resolution | Enabled / Enabled |

<table><tr><td align="center"><a href="images/screenshot-01.png"><img src="images/screenshot-01.png" alt="Screenshot 01: VPC DNS settings enabled." width="780"></a></td></tr></table>

<p><sub><strong>Screenshot 01:</strong> VPC DNS settings enabled.</sub></p>

I created `SY-EFS-SG` in the same VPC. Rather than allowing NFS from an entire CIDR, I referenced the existing EC2 security group as the inbound source. Security groups are stateful; the existing subnet NACLs must independently permit the necessary flows and return traffic.

| Setting | Value |
|---|---|
| Security group | SY-EFS-SG (`sg-01cbc1289073f9c9`) |
| Description | Allows NFS access from authorized EC2 instances |
| Inbound | NFS / TCP 2049 |
| Source | `sg-08421f1f0ccf9f7d4` (SY-NACL-Test-SG) |
| Outbound | One rule; not expanded in the screenshot |

The mount targets use this dedicated group; the EC2 clients use their existing client group. EFS traffic uses private VPC addresses even though the clients are in public subnets.

<table><tr><td align="center"><a href="images/screenshot-02.png"><img src="images/screenshot-02.png" alt="Screenshot 02: Dedicated EFS security group with TCP 2049 from the client security group." width="780"></a></td></tr></table>

<p><sub><strong>Screenshot 02:</strong> Dedicated EFS security group with TCP 2049 from the client security group.</sub></p>

<p align="center"><img src="images/security-path.svg" alt="Network and file access controls" width="850"></p>

*A successful connection must satisfy each applicable control; a security group is not a user authentication mechanism.*

## 03 Creating the Regional file system

### 3.1 File system settings

I opened EFS > Create file system > Customize. Regional storage was appropriate for clients in two AZs. I selected the default AWS-managed EFS KMS key instead of the custom S3 key used in an earlier exercise. I disabled automatic backups for the temporary demonstration, not as a production recommendation.

| Setting | Actual value |
|---|---|
| Name | SY-EFS-Shared |
| Storage type | Regional |
| Performance | General Purpose |
| Throughput | Enhanced / Elastic |
| Encryption at rest | Enabled |
| KMS key | Default `aws/elasticfilesystem` |
| Infrequent Access transition | 30 days since last access |
| Archive transition | 90 days since last access |
| Transition back to Standard | None |
| Automatic backups | Disabled |
| Tags | Project=SY-AWS-Training; Purpose=SharedFileStorage |

Elastic throughput suits workloads whose access patterns are not known in advance. Provisioned throughput is useful when throughput requirements are known; Bursting scales its baseline with stored data. Lifecycle management moves eligible files to colder classes based on access patterns; it does not create backups.

<table><tr><td align="center"><a href="images/screenshot-03.png"><img src="images/screenshot-03.png" alt="Screenshot 03: Regional file system, lifecycle settings and encryption at rest." width="780"></a></td></tr></table>

<p><sub><strong>Screenshot 03:</strong> Regional file system, lifecycle settings and encryption at rest.</sub></p>

<table><tr><td align="center"><a href="images/screenshot-04.png"><img src="images/screenshot-04.png" alt="Screenshot 04: Elastic throughput and resource tags." width="780"></a></td></tr></table>

<p><sub><strong>Screenshot 04:</strong> Elastic throughput and resource tags.</sub></p>

### 3.2 Network access

I selected the existing VPC, enabled mount target creation, chose one target in each public subnet, removed the default security group and attached `SY-EFS-SG` to both. I initially entered subnet CIDRs in the optional IPv4 fields; the wizard rejected them. The fields require individual available addresses, not ranges. I cleared them so EFS could allocate addresses automatically.

| AZ | Subnet | Address assignment |
|---|---|---|
| us-east-1a | SY-NACL-Public-A | Automatic |
| us-east-1b | SY-NACL-Public-B | Automatic |

<table><tr><td align="center"><a href="images/screenshot-05.png"><img src="images/screenshot-05.png" alt="Screenshot 05: Corrected network access configuration with automatic private IPv4 assignment." width="780"></a></td></tr></table>

<p><sub><strong>Screenshot 05:</strong> Corrected network access configuration with automatic private IPv4 assignment.</sub></p>

### 3.3 File system policy

I corrected an initial selection of Prevent anonymous access and instead enabled Enforce in-transit encryption for all clients. I did not require IAM client authorization because the clients had no instance roles for this exercise. The policy allowed mounting, writing and root access via a mount target, but explicitly denied requests when secure transport was false.

The following is the substantive policy, with generated statement identifiers omitted for readability:

```json
{
  "Version": "2012-10-17",
  "Statement": [
    {
      "Effect": "Allow",
      "Principal": {"AWS": "*"},
      "Action": ["elasticfilesystem:ClientRootAccess", "elasticfilesystem:ClientWrite", "elasticfilesystem:ClientMount"],
      "Condition": {"Bool": {"elasticfilesystem:AccessedViaMountTarget": "true"}}
    },
    {
      "Effect": "Deny",
      "Principal": {"AWS": "*"},
      "Action": "*",
      "Condition": {"Bool": {"aws:SecureTransport": "false"}}
    }
  ]
}
```

The wildcard principal is a lab simplification. Network reachability and file permissions are still required. The explicit Deny overrides a conflicting Allow. In production, IAM-authenticated mounts and scoped access points can reduce access further.

<table><tr><td align="center"><a href="images/screenshot-06.png"><img src="images/screenshot-06.png" alt="Screenshot 06: Corrected TLS-enforcing file system policy." width="780"></a></td></tr></table>

<p><sub><strong>Screenshot 06:</strong> Corrected TLS-enforcing file system policy.</sub></p>

<p align="center"><img src="images/encryption.svg" alt="Two independent encryption controls" width="850"></p>

*The file system policy enforces TLS independently of the KMS-backed encryption of stored files.*

### 3.4 Review and creation

I reviewed the settings, tags, two mount targets and policy before creating the file system. The optional address fields remained blank, which was intentional. The review KMS key field was blank because no custom key was selected.

<table><tr><td align="center"><a href="images/screenshot-07.png"><img src="images/screenshot-07.png" alt="Screenshot 07: File system configuration review." width="780"></a></td></tr></table>

<p><sub><strong>Screenshot 07:</strong> File system configuration review.</sub></p>

<table><tr><td align="center"><a href="images/screenshot-08.png"><img src="images/screenshot-08.png" alt="Screenshot 08: Tag and mount target review." width="780"></a></td></tr></table>

<p><sub><strong>Screenshot 08:</strong> Tag and mount target review.</sub></p>

<table><tr><td align="center"><a href="images/screenshot-09.png"><img src="images/screenshot-09.png" alt="Screenshot 09: File system policy review." width="780"></a></td></tr></table>

<p><sub><strong>Screenshot 09:</strong> File system policy review.</sub></p>

After creation, the file system became Available with an initial metered size of 6.00 KiB. I opened its Network tab to verify both mount targets.

| Property | Actual value |
|---|---|
| File system ID | `fs-046d79c1cd73d6571` |
| DNS name | `fs-046d79c1cd73d6571.efs.us-east-1.amazonaws.com` |
| KMS key | `719569bd-3332-4f0e-8d3b-08fcd181f5b2` (`aws/elasticfilesystem`) |
| Mount target A | `fsmt-03d149b7ddb8d589e`, 10.0.0.158 |
| Mount target B | `fsmt-00929839304b5cc83`, 10.0.1.8 |
| Mount target states | Available / Available |
| Replication overwrite protection | Enabled (not a configured replication destination) |

<table><tr><td align="center"><a href="images/screenshot-10.png"><img src="images/screenshot-10.png" alt="Screenshot 10: Successful file system creation." width="780"></a></td></tr></table>

<p><sub><strong>Screenshot 10:</strong> Successful file system creation.</sub></p>

<table><tr><td align="center"><a href="images/screenshot-11.png"><img src="images/screenshot-11.png" alt="Screenshot 11: File system properties and both available mount targets." width="780"></a></td></tr></table>

<p><sub><strong>Screenshot 11:</strong> File system properties and both available mount targets.</sub></p>

## 04 Preparing EC2 clients

I reused the existing client A and launched client B in Public-B. When the security group was not visible, I identified that the launch wizard had selected a different VPC. Selecting SY-NACL-VPC made the original group available again, so no replacement was required.

| Property | Client A | Client B |
|---|---|---|
| Name | SY-NACL-Test-EC2 | SY-EFS-EC2-B |
| Instance ID | `i-0b9b7b09774346ec7` | `i-0a90bb116130286a3` |
| Instance type | t3.micro | t3.micro |
| OS | Amazon Linux 2023 | Amazon Linux 2023 |
| AZ | us-east-1a | us-east-1b |
| Private IP | 10.0.0.31 | 10.0.1.138 |
| Public IPv4 after correction | 54.84.207.79 | 34.201.25.107 |
| Key pair | sy-aws-training | sy-aws-training |
| Client security group | SY-NACL-Test-SG | SY-NACL-Test-SG |
| IMDSv2 | Required | Required |

### 4.1 Troubleshooting — omitted public IP

After launching client B, I noticed that I had forgotten to enable auto-assignment of a public IPv4 address. The instance was running in Public-B but lacked a public address. An internet gateway route alone does not give a private-only IPv4 instance direct public IPv4 connectivity. This would prevent direct SSH from my workstation and installation of packages over the public internet in this configuration. EFS itself does not require a public IP.

<table><tr><td align="center"><a href="images/screenshot-12.png"><img src="images/screenshot-12.png" alt="Screenshot 12: Second instance running without a public IPv4 address." width="780"></a></td></tr></table>

<p><sub><strong>Screenshot 12:</strong> Second instance running without a public IPv4 address.</sub></p>

I opened EC2 > Instances > Actions > Networking > Manage IP addresses and enabled Auto-assign public IP for the existing primary interface. I saved the change and verified the assigned address and DNS name. The instance and its private IP remained unchanged; I did not allocate an Elastic IP or recreate the instance.

<table><tr><td align="center"><a href="images/screenshot-13.png"><img src="images/screenshot-13.png" alt="Screenshot 13: Automatic public IP assignment enabled on the existing interface." width="780"></a></td></tr></table>

<p><sub><strong>Screenshot 13:</strong> Automatic public IP assignment enabled on the existing interface.</sub></p>

<table><tr><td align="center"><a href="images/screenshot-14.png"><img src="images/screenshot-14.png" alt="Screenshot 14: Successful address assignment; private address preserved." width="780"></a></td></tr></table>

<p><sub><strong>Screenshot 14:</strong> Successful address assignment; private address preserved.</sub></p>

> [!TIP]
> **Knowledge check:** Does a public subnet automatically give every EC2 instance a public IP? **No.** Public routing, public addressing, and security controls are independent.

## 05 Mounting and writing from Instance A

### 5.1 Install the EFS client

I connected to the existing EC2 instance from PowerShell using my local SSH key. I installed only the required package, not a full OS upgrade.

```powershell
ssh -i "sy-aws-training.pem" ec2-user@54.84.207.79
```

```bash
sudo dnf install -y amazon-efs-utils
sudo mkdir -p /efs
rpm -q amazon-efs-utils
ls -ld /efs
```

The installation completed with `amazon-efs-utils-4.0.0-1.amzn2023.x86_64` and `stunnel-5.58-1.amzn2023.0.2.x86_64`. The mount directory was owned by root with mode 755. Installing stunnel as a dependency does not establish that stunnel, rather than efs-proxy, carried the actual connection.

<table><tr><td align="center"><a href="images/screenshot-15.png"><img src="images/screenshot-15.png" alt="Screenshot 15: EFS utilities installed and local mount directory created." width="780"></a></td></tr></table>

<p><sub><strong>Screenshot 15:</strong> EFS utilities installed and local mount directory created.</sub></p>

### 5.2 Mount using TLS

```bash
sudo mount -t efs -o tls fs-046d79c1cd73d6571:/ /efs
df -hT /efs
findmnt /efs
```

| Component | Meaning |
|---|---|
| `-t efs` | Use the AWS mount helper |
| `-o tls` | Request encrypted transport |
| `fs-...:/` | Identify the file system and its root |
| `/efs` | Local directory at which the shared filesystem appears |

I observed `127.0.0.1:/` as the source, `nfs4` as the type, NFS version 4.1, read/write access and 1 MiB read/write buffers. The local loopback is consistent with a local TLS proxy, not local file storage. The reported 8.0E logical capacity is not preallocated or billable storage.

<table><tr><td align="center"><a href="images/screenshot-16.png"><img src="images/screenshot-16.png" alt="Screenshot 16: TLS mount and NFS verification on Instance A." width="780"></a></td></tr></table>

<p><sub><strong>Screenshot 16:</strong> TLS mount and NFS verification on Instance A.</sub></p>

<p align="center"><img src="images/tls-mount.svg" alt="Why the mount source is loopback" width="850"></p>

*Conceptual mount-helper path; actual TLS implementation was not packet-traced.*

### 5.3 Create a shared directory and files

I created a dedicated directory owned by `ec2-user`, rather than setting world-writable permissions on the entire file system.

```bash
sudo mkdir -p /efs/shared
sudo chown ec2-user:ec2-user /efs/shared
cd /efs/shared
echo "SY-AWS-Training bySRKN: Amazon EFS shared storage demonstration" > project-info.txt
echo "Created by Instance A - $(hostname)" > instance-a.txt
date -u > creation-time.txt
ls -lh
cat *.txt
```

| File | Size | Observation |
|---|---:|---|
| creation-time.txt | 29 bytes | Fri Dec 4 06:39:40 UTC 2026 |
| instance-a.txt | 50 bytes | Created by ip-10-0-0-31.ec2.internal |
| project-info.txt | 64 bytes | Customized project description |

Each file was owned by `ec2-user:ec2-user`, with mode 644.

<table><tr><td align="center"><a href="images/screenshot-17.png"><img src="images/screenshot-17.png" alt="Screenshot 17: Shared directory and three test files created on Instance A." width="780"></a></td></tr></table>

<p><sub><strong>Screenshot 17:</strong> Shared directory and three test files created on Instance A.</sub></p>

## 06 Cross-AZ access and bidirectional verification

### 6.1 Prepare the second client

I connected to Instance B in a separate terminal and installed the same mount helper.

```powershell
ssh -i "sy-aws-training.pem" ec2-user@34.201.25.107
```

```bash
hostname
sudo dnf install -y amazon-efs-utils
sudo mkdir -p /efs
rpm -q amazon-efs-utils
```

The hostname identified 10.0.1.138 and the installed EFS utilities version matched Instance A.

<table><tr><td align="center"><a href="images/screenshot-18.png"><img src="images/screenshot-18.png" alt="Screenshot 18: EFS client installation on Instance B." width="780"></a></td></tr></table>

<p><sub><strong>Screenshot 18:</strong> EFS client installation on Instance B.</sub></p>

### 6.2 Mount and read existing files

```bash
sudo mount -t efs -o tls fs-046d79c1cd73d6571:/ /efs
hostname
df -hT /efs
findmnt /efs
cd /efs/shared
ls -lh
cat *.txt
```

I verified the same NFS 4.1 mount and all three original files, including the creation timestamp and Instance A's hostname. No copying or synchronization commands were required.

<table><tr><td align="center"><a href="images/screenshot-19.png"><img src="images/screenshot-19.png" alt="Screenshot 19: Instance B mounts EFS and reads files from Instance A." width="780"></a></td></tr></table>

<p><sub><strong>Screenshot 19:</strong> Instance B mounts EFS and reads files from Instance A.</sub></p>

### 6.3 Write from Instance B

```bash
cd /efs/shared
echo "Created by Instance B - $(hostname)" > instance-b.txt
echo "Cross-AZ write verified by Instance B - $(hostname)" >> project-info.txt
ls -lh
cat instance-b.txt
cat project-info.txt
```

The `>` operator created the new file, while `>>` appended to the existing file without discarding its original content. I observed `instance-b.txt` at 51 bytes and `project-info.txt` growing from 64 to 131 bytes.

<table><tr><td align="center"><a href="images/screenshot-20.png"><img src="images/screenshot-20.png" alt="Screenshot 20: New file and appended project description on Instance B." width="780"></a></td></tr></table>

<p><sub><strong>Screenshot 20:</strong> New file and appended project description on Instance B.</sub></p>

### 6.4 Read the changes from Instance A

I returned to Instance A and verified the new file and updated text.

```bash
hostname
cd /efs/shared
ls -lh
cat instance-b.txt
cat project-info.txt
```

| File | Final size | Origin |
|---|---:|---|
| creation-time.txt | 29 B | A |
| instance-a.txt | 50 B | A |
| instance-b.txt | 51 B | B |
| project-info.txt | 131 B | A; appended by B |
| Total logical content | 261 B | Not a metered billing measurement |

<table><tr><td align="center"><a href="images/screenshot-21.png"><img src="images/screenshot-21.png" alt="Screenshot 21: Instance A reads Instance B’s new file and modifications." width="706"></a></td></tr></table>

<p><sub><strong>Screenshot 21:</strong> Instance A reads Instance B’s new file and modifications.</sub></p>

<p align="center"><img src="images/shared-files.svg" alt="Verified bidirectional file sharing" width="850"></p>

*Both clients accessed the same four files. Their logical content totaled 261 bytes; filesystem metadata and metering differ from file content size.*

> [!NOTE]
> **Key takeaway:** The experiment proved sequential reads and writes across AZs to one file system. It did not test simultaneous conflicting writes, locking, throughput, AZ failure or plaintext-mount rejection.

## 07 Cleanup and final state

I retained EFS and both clients temporarily so that the existing instances could be reused for [AWS Global Accelerator](../Lab25-Global-Accelerator/AWS-Global-Accelerator.md). During consolidated cleanup I unmounted EFS from Instance A. Instance B reported `device is busy`; retrying did not resolve it. Because both clients were scheduled for deletion, I terminated the instances first, then deleted the file system. This avoided forcibly killing processes or using a lazy unmount. The demonstration files were permanently removed.

| Resource | Final state |
|---|---|
| EFS and mount targets | Deleted (confirmed) |
| Both EC2 clients | Terminated (confirmed) |
| Dedicated EFS security group / training VPC | Removed during VPC deletion (confirmed) |
| EBS volumes and snapshots | None reported in N. Virginia |
| AWS-managed KMS key | Retained, as expected |
| Billing | No actual invoice measurement; account-wide zero cost not established |

## 08 Exam review and production considerations

| Question | Answer | Reason |
|---|---|---|
| What port does EFS use? | TCP 2049 | NFS traffic reaches mount targets on this port. |
| Does an EC2 public IP enable EFS access? | No | EFS uses private networking and appropriate NFS permissions. |
| Is encryption at rest enough for encrypted network traffic? | No | TLS must be configured independently. |
| How does Regional differ from One Zone? | Multi-AZ storage vs single-AZ storage | Regional is designed for greater resilience. |
| When would EBS be preferred? | Block storage for a boot disk or database | EBS supplies a block device rather than a shared NFS namespace. |
| What happens if one client is terminated? | EFS persists until independently deleted | Compute and filesystem lifecycles are separate. |

For production, I would use private client subnets, IAM roles and `tls,iam` where suitable, scoped access points and root-squashing or least-privilege POSIX permissions. I would enable backups based on recovery objectives, monitor throughput and storage classes, and configure persistent mounts only after testing. An example `/etc/fstab` entry is `fs-EXAMPLE:/ /efs efs _netdev,tls 0 0`; this is an illustrative future configuration, not a step performed in this activity.

The implementation strengthened the original exercise by restricting NFS to the client security group, enabling encryption at rest and requiring TLS instead of a plain NFS mount. I did not perform an unencrypted negative test or an AZ outage simulation. Those are valid follow-up tests, not verified results.

## 09 Cost estimate

Illustrative 730-hour month in us-east-1, on-demand Linux, before credits or tax. The two 8 GiB gp3 volumes are a modeling assumption; actual EBS size was not separately verified here. The workload is hypothetical: 1 GB Standard storage, 1 GB read and 1 GB write.

| Component | Calculation | USD/month |
|---|---|---:|
| Two t3.micro instances | 2 × 730 × $0.0104 | $15.18 |
| Two public IPv4 addresses | 2 × 730 × $0.005 | $7.30 |
| Two 8 GiB gp3 volumes | 16 × $0.08 | $1.28 |
| EFS Standard | 1 GB × $0.30 | $0.30 |
| Elastic throughput reads | 1 GB × $0.03 | $0.03 |
| Elastic throughput writes | 1 GB × $0.06 | $0.06 |
| Illustrative total | Shared compute + modeled EFS | **$24.15** |

EFS-only modeled incremental cost is $0.39. Actual small-file metering, duration, traffic, T3 surplus credits, cross-AZ transfers, storage-class minimums and other services can alter costs. AWS-managed KMS keys have no monthly key storage fee. No NAT gateway or backup storage was included. Do not add the same compute baseline twice when comparing the next activity.

## 10 Technical competencies and references

| Skill | Demonstrated evidence |
|---|---|
| VPC networking | DNS settings and mount targets in two AZs |
| Least-privilege network access | NFS rule referencing EC2 group |
| Storage configuration | Regional encrypted EFS with Elastic throughput and lifecycle policies |
| Linux administration | Package installation, mount helper, `df`, `findmnt`, ownership and permissions |
| Troubleshooting | Corrected subnet CIDR field, VPC selection and public IP assignment |
| Distributed storage verification | Both clients read and wrote shared files |

### Consolidated command reference

| Command | Purpose |
|---|---|
| `sudo dnf install -y amazon-efs-utils` | Install EFS helper |
| `sudo mkdir -p /efs` | Prepare mount directory |
| `sudo mount -t efs -o tls fs-046d79c1cd73d6571:/ /efs` | Mount with encryption |
| `df -hT /efs` / `findmnt /efs` | Verify mounted filesystem |
| `sudo chown ec2-user:ec2-user /efs/shared` | Set shared directory ownership |
| `ls -lh` / `cat` / `date -u` | Inspect files and record timestamps |
| `cd ~` / `sudo umount /efs` | Leave directory and unmount |

### Official references

- [Amazon EFS documentation](https://docs.aws.amazon.com/efs/latest/ug/whatisefs.html)
- [Mount targets](https://docs.aws.amazon.com/efs/latest/ug/accessing-fs.html)
- [Mount helper](https://docs.aws.amazon.com/efs/latest/ug/efs-mount-helper.html)
- [EFS DNS and NFS access](https://docs.aws.amazon.com/efs/latest/ug/mounting-fs-mount-cmd-dns-name.html)
- [EFS access points](https://docs.aws.amazon.com/efs/latest/ug/efs-access-points.html)
- [EFS pricing](https://aws.amazon.com/efs/pricing/) and [FAQ pricing examples](https://aws.amazon.com/efs/faq/)
- [EC2 T3 pricing](https://aws.amazon.com/ec2/instance-types/t3/), [VPC IPv4 pricing](https://aws.amazon.com/vpc/pricing/), [EBS pricing](https://aws.amazon.com/ebs/pricing/)
- [SAA-C03 exam guide](https://docs.aws.amazon.com/aws-certification/latest/solutions-architect-associate-03/solutions-architect-associate-03.html)

---
**AWS Training by SRKN**
