<p align="center"><img src="../../assets/dynamodb-banner.svg" alt="AWS Training by SRKN — Amazon DynamoDB" width="850"></p>

# Amazon DynamoDB — NoSQL Data Modeling, Queries & Secondary Indexes
**AMAZON DYNAMODB / NOSQL / COMPOSITE KEYS / GSI / PARTIQL / CLOUDWATCH**

Amazon DynamoDB is a fully managed, serverless NoSQL database service that supports key-value and document data models. It provides low-latency access at scale without requiring applications to provision database servers, manage operating systems or distribute data manually. DynamoDB is particularly useful when an application has identifiable access patterns and needs predictable performance as request volume changes.

I created a music catalog in DynamoDB, modeled its items using a composite primary key, and compared full table scans with targeted queries and numeric filter expressions. I then created a global secondary index to support album-based retrieval, verified automatic propagation of an item update, and executed SQL-compatible PartiQL statements against the table and index. I examined CloudWatch metrics and recovery settings before deleting the temporary database.

---

## Contents

- [Architecture Highlight](#architecture-highlight)
- [01 Purpose and Learning Objectives](#01-purpose-and-learning-objectives)
- [02 Creating the DynamoDB Table](#02-creating-the-dynamodb-table)
- [03 Creating and Modeling Items](#03-creating-and-modeling-items)
- [04 Retrieving Items with Scan and Query](#04-retrieving-items-with-scan-and-query)
- [05 Creating and Querying a Global Secondary Index](#05-creating-and-querying-a-global-secondary-index)
- [06 Updating Items and Verifying Index Synchronization](#06-updating-items-and-verifying-index-synchronization)
- [07 Querying DynamoDB with PartiQL](#07-querying-dynamodb-with-partiql)
- [08 Monitoring DynamoDB with CloudWatch](#08-monitoring-dynamodb-with-cloudwatch)
- [09 Reviewing Backup and Recovery Settings](#09-reviewing-backup-and-recovery-settings)
- [10 Resource Cleanup and Verification](#10-resource-cleanup-and-verification)
- [11 AWS Cost Estimate — Monthly Usage Scenario](#11-aws-cost-estimate--monthly-usage-scenario)
- [12 SAA-C03 Review and Production Design](#12-saa-c03-review-and-production-design)
- [Technical Competencies](#technical-competencies)
- [AWS Documentation](#aws-documentation)

## Architecture Highlight

The music catalog consisted of a single-Region DynamoDB Standard table with on-demand capacity, an AWS-owned encryption key and a global secondary index. I interacted with both access paths through the AWS Management Console. DynamoDB maintained the index and published operational metrics to CloudWatch without requiring a separate application server.

<p align="center"><img src="images/dynamodb-architecture.svg" alt="Music catalog architecture integrating the base table, secondary index and CloudWatch." width="850"></p>

*Music catalog architecture integrating the base table, secondary index and CloudWatch.*

## 01 Purpose and Learning Objectives

DynamoDB data modeling begins with how an application needs to retrieve information. A music service might need to list songs by artist, look up a specific song, or retrieve every track associated with an album. These access patterns determine the primary key and any additional indexes. The focus of this implementation was to understand how those choices influence retrieval scope, capacity consumption and operational cost.

### 1.1 Industry use cases

| Use case | Why DynamoDB is suitable |
|---|---|
| E-commerce shopping carts | Retrieve and update customer-specific state with low latency during traffic peaks. |
| Gaming profiles and state | Store frequently accessed player attributes using known identifiers. |
| IoT device metadata | Retrieve device configuration and model time-ordered events with composite keys. |
| Serverless applications | Persist application state without maintaining database servers. |
| Media catalogs | Model artist, album or user-centric access patterns using primary keys and indexes. |
| Financial workflow metadata | Record transaction state or idempotency identifiers with conditional writes where appropriate. |

### 1.2 Relational versus NoSQL architecture

| Feature | Amazon RDS | Amazon DynamoDB |
|---|---|---|
| Data model | Relational tables and relationships | Key-value and document items |
| Data retrieval | SQL, including joins where supported | Key-based API operations and PartiQL |
| Schema | Defined columns and constraints | Required key schema; flexible non-key attributes |
| Capacity | Engine-dependent instance or serverless options | On-demand or provisioned requests |
| Modeling approach | Entity relationships and normalization | Application access patterns and deliberate denormalization |

A relational database remains appropriate when joins, complex relationships and flexible analytical queries are central requirements. DynamoDB is a different architectural choice, not a universal replacement for relational databases.

### 1.3 Implementation objectives

- Configure a table with a composite primary key and insert typed attributes.
- Compare Scan, Query, key conditions and filter expressions using the same dataset.
- Introduce an alternative access pattern with a global secondary index (GSI).
- Update an item and verify that its projected attribute is synchronized to the index.
- Use PartiQL to query both access paths and inspect CloudWatch monitoring.
- Review backup settings, estimate operating costs and remove temporary resources.

> [!IMPORTANT]
> **SAA-C03 Exam Connection:** Choose DynamoDB for workloads with well-defined key-based access patterns and managed scaling. Choose a relational engine when application requirements depend on relational features rather than assuming NoSQL is always preferable.

## 02 Creating the DynamoDB Table

### 2.1 Defining the primary key

I opened **DynamoDB > Tables** in **US East (N. Virginia), `us-east-1`**. No existing DynamoDB tables were listed in the selected account and Region.

<table><tr><td align="center"><a href="images/screenshot-01.png"><img src="images/screenshot-01.png" alt="Screenshot 01: Initial DynamoDB table inventory." width="820"></a></td></tr></table>

<p><sub><strong>Screenshot 01:</strong> Initial DynamoDB table inventory.</sub></p>

I selected **Create table** and configured the table name and a composite primary key. `Artist` identifies a logical collection of songs; `SongTitle` distinguishes individual songs within that collection. Both key attributes use String data types. Non-key attributes do not need to be declared at table creation.

<table><tr><td align="center"><a href="images/screenshot-02.png"><img src="images/screenshot-02.png" alt="Screenshot 02: Table creation form and default settings." width="820"></a></td></tr></table>

<p><sub><strong>Screenshot 02:</strong> Table creation form and default settings.</sub></p>

| Setting | Configuration |
|---|---|
| Table name | `SY-Music` |
| Region | `us-east-1` |
| Partition key | `Artist` (String) |
| Sort key | `SongTitle` (String) |
| Table class | DynamoDB Standard |
| Capacity mode | On-demand |
| Explicit maximum read/write throughput | Not configured |
| Local secondary indexes | None |
| Global secondary indexes | None at creation |
| Encryption key management | AWS-owned key |
| Deletion protection | Off |
| Resource-based policy | Not active |

<table><tr><td align="center"><a href="images/screenshot-03.png"><img src="images/screenshot-03.png" alt="Screenshot 03: Final key and default table settings." width="820"></a></td></tr></table>

<p><sub><strong>Screenshot 03:</strong> Final key and default table settings.</sub></p>

<p align="center"><img src="images/dynamodb-data-model.svg" alt="Required key attributes and flexible non-key attributes." width="850"></p>

*Required key attributes and flexible non-key attributes.*

DynamoDB hashes partition key values to distribute items. Items sharing a partition key can be retrieved in sort-key order. The pair of primary key values must be unique in the table; `Artist` alone does not uniquely identify every song. Logical item collections do not imply a one-to-one mapping to physical storage partitions. An application should select partition keys that distribute load rather than concentrate traffic on a small number of hot keys.

### 2.2 Capacity mode and table class

I retained on-demand capacity because the catalog receives only occasional interactive requests. This avoids configuring a sustained provisioned request rate. DynamoDB Standard is appropriate for a general-purpose table; Standard-IA trades lower storage rates for higher request rates and is more useful for workloads with large, infrequently accessed datasets.

| Capacity mode | Billing and behavior | Suitable workloads |
|---|---|---|
| On-demand | Charges per consumed read/write request unit; automatically adapts capacity within service scaling limits | New, variable or intermittent traffic |
| Provisioned | Charges for configured read/write capacity; optional automatic scaling adjusts settings | Predictable sustained workloads with capacity planning |

<p align="center"><img src="images/dynamodb-capacity.svg" alt="Conceptual comparison of on-demand and provisioned capacity." width="850"></p>

*Conceptual comparison of on-demand and provisioned capacity.*

For ordinary reads of items up to 4 KB, one strongly consistent read consumes one read unit, an eventually consistent read consumes half a unit, and a transactional read consumes two. Ordinary writes use one write unit per 1 KB of item size, rounded up; transactional writes consume twice the units. Query and Scan calculate consumption from the data evaluated, with applicable rounding and minimum charges. In on-demand mode, billing uses read request units (RRUs) and write request units (WRUs), although the Console reports consumed capacity in RCU terminology.

### 2.3 Encryption at rest

In my previous [AWS KMS, CloudTrail and S3 encryption implementation](../Lab18-AWS-KMS-CloudTrail-S3/AWS-KMS-CloudTrail-S3-Encryption.md), I used a customer-managed key to control access to encrypted object data. For this database, I selected the default AWS-owned key because no independent key policy or customer-controlled cryptographic lifecycle was required. Encryption at rest is enabled for DynamoDB tables regardless of the selected key type.

| Key option | Management and control |
|---|---|
| AWS-owned | AWS owns and manages the key; no separate customer KMS key or API charge. |
| AWS-managed | The account's `aws/dynamodb` key is managed by AWS; applicable KMS request charges may apply. |
| Customer-managed | Customer defines key policies and lifecycle, with applicable key and request charges. |

<p align="center"><img src="images/dynamodb-encryption.svg" alt="DynamoDB encryption key management options." width="850"></p>

*DynamoDB encryption key management options.*

Encryption protects stored data; it does not grant permission to read or modify items. DynamoDB API access still depends on IAM authorization and applicable resource policies. No custom key or resource-based policy was configured for this table.

### 2.4 Resource tags and creation

I applied resource tags to identify the purpose and ownership of the database before creating it. Tags are useful for cost allocation, operational inventory and authorization when used with appropriate IAM conditions.

| Tag | Value |
|---|---|
| `Project` | `SY-AWS-Training` |
| `Environment` | `Training` |
| `Purpose` | `NoSQLDatabase` |
| `ManagedBy` | `Manual` |

<table><tr><td align="center"><a href="images/screenshot-04.png"><img src="images/screenshot-04.png" alt="Screenshot 04: DynamoDB resource tags." width="820"></a></td></tr></table>

<p><sub><strong>Screenshot 04:</strong> DynamoDB resource tags.</sub></p>

I created the table and verified that it reached **Active** status. The initial inventory displayed the expected primary keys, on-demand read/write capacity, no indexes and zero bytes before data insertion.

<table><tr><td align="center"><a href="images/screenshot-05.png"><img src="images/screenshot-05.png" alt="Screenshot 05: Successfully created SY-Music table." width="820"></a></td></tr></table>

<p><sub><strong>Screenshot 05:</strong> Successfully created SY-Music table.</sub></p>

> [!TIP]
> **Knowledge Check — Can multiple items share `Artist`?**  
> **Answer:** Yes, provided their `SongTitle` values differ.  
> **Reason:** The composite primary key identifies an item by the combination of both attributes, not by the partition key alone.

> [!NOTE]
> **Key takeaway:** Define the key schema around the application's access patterns before creating the table. Changing a base table's primary key generally requires a new table and data migration.

## 03 Creating and Modeling Items

### 3.1 First item and typed JSON

I opened **Explore items**, selected `SY-Music` and chose **Create item**. The primary key fields were already present. I added `AlbumTitle` as a String and `Awards` as a Number to represent additional song metadata.

<table><tr><td align="center"><a href="images/screenshot-06.png"><img src="images/screenshot-06.png" alt="Screenshot 06: First song configured in Form view." width="820"></a></td></tr></table>

<p><sub><strong>Screenshot 06:</strong> First song configured in Form view.</sub></p>

I switched to the DynamoDB JSON view to examine the low-level representation of the same item.

```json
{
  "Artist": {"S": "Beyonce"},
  "SongTitle": {"S": "Survivor"},
  "AlbumTitle": {"S": "DestinyChilds"},
  "Awards": {"N": "10"}
}
```

The `S` and `N` descriptors identify the DynamoDB attribute types. Although the Number value is encoded as a string in the low-level API representation, DynamoDB interprets it numerically. Other supported attribute types include Binary, Boolean, Null, Map, List and sets of scalar values.

<table><tr><td align="center"><a href="images/screenshot-07.png"><img src="images/screenshot-07.png" alt="Screenshot 07: First item in DynamoDB JSON format." width="820"></a></td></tr></table>

<p><sub><strong>Screenshot 07:</strong> First item in DynamoDB JSON format.</sub></p>

I saved the item and verified that the result inventory contained the expected key and attribute values.

<table><tr><td align="center"><a href="images/screenshot-08.png"><img src="images/screenshot-08.png" alt="Screenshot 08: First item successfully stored." width="820"></a></td></tr></table>

<p><sub><strong>Screenshot 08:</strong> First item successfully stored.</sub></p>

### 3.2 Multiple items with a shared partition key

I added a second song under the same `Artist` value but with a different `SongTitle`. The two songs could coexist because the complete primary key was different. The non-key metadata remained independently editable for each item.

<table><tr><td align="center"><a href="images/screenshot-09.png"><img src="images/screenshot-09.png" alt="Screenshot 09: Second song configured with a distinct sort key." width="820"></a></td></tr></table>

<p><sub><strong>Screenshot 09:</strong> Second song configured with a distinct sort key.</sub></p>

<table><tr><td align="center"><a href="images/screenshot-10.png"><img src="images/screenshot-10.png" alt="Screenshot 10: Two items sharing the artist partition key." width="820"></a></td></tr></table>

<p><sub><strong>Screenshot 10:</strong> Two items sharing the artist partition key.</sub></p>

### 3.3 Complete initial dataset

I added `Healing` under `FamousArtist`, introducing a second partition key value. The resulting three-item inventory served as the baseline for my retrieval experiments.

| Artist (String, PK) | SongTitle (String, SK) | AlbumTitle (String) | Awards (Number) |
|---|---|---|---:|
| Beyonce | Survivor | DestinyChilds | 10 |
| Beyonce | Sigle Ladies | I am fierce | 3 |
| FamousArtist | Healing | Decades | 5 |

<table><tr><td align="center"><a href="images/screenshot-11.png"><img src="images/screenshot-11.png" alt="Screenshot 11: Complete three-item music catalog." width="820"></a></td></tr></table>

<p><sub><strong>Screenshot 11:</strong> Complete three-item music catalog.</sub></p>

<p align="center"><img src="images/dynamodb-item-collections.svg" alt="Logical item collections grouped by Artist and distinguished by SongTitle." width="850"></p>

*Logical item collections grouped by Artist and distinguished by SongTitle.*

> [!IMPORTANT]
> **SAA-C03 Exam Connection:** An item must contain every primary key attribute with its declared type. Other attributes may differ between items. DynamoDB imposes a 400 KB item size limit; large binary files are often better stored in S3 with a DynamoDB metadata reference.

> [!TIP]
> **Knowledge Check — What happens if a normal PutItem uses an existing composite primary key?**  
> **Answer:** It replaces the existing item unless a condition prevents the write.  
> **Reason:** The key identifies an existing record rather than a second independent item. Conditional expressions are useful to guard against unintended overwrites.

## 04 Retrieving Items with Scan and Query

### 4.1 Full table Scan

I opened **Explore items > Scan, query or search items**, selected Scan and the base table, retained All attributes and ran the operation without filters. A Scan evaluates items throughout the selected table or index. For larger datasets it can require multiple requests because each response evaluates at most 1 MB before filtering; pagination is necessary when a continuation key is returned.

<table><tr><td align="center"><a href="images/screenshot-12.png"><img src="images/screenshot-12.png" alt="Screenshot 12: Full table Scan configuration." width="820"></a></td></tr></table>

<p><sub><strong>Screenshot 12:</strong> Full table Scan configuration.</sub></p>

The completed operation reported three evaluated items, three returned items, 100% efficiency and two consumed read capacity units.

<table><tr><td align="center"><a href="images/screenshot-13.png"><img src="images/screenshot-13.png" alt="Screenshot 13: Full table Scan results and capacity statistics." width="820"></a></td></tr></table>

<p><sub><strong>Screenshot 13:</strong> Full table Scan results and capacity statistics.</sub></p>

### 4.2 Partition key Query

I selected Query and entered `Beyonce` as the `Artist` partition key value. I left the sort key value and filters empty. Query requires equality on the selected table or index partition key, with an optional sort key condition such as equality, a range or `begins_with`.

<table><tr><td align="center"><a href="images/screenshot-14.png"><img src="images/screenshot-14.png" alt="Screenshot 14: Partition key Query configuration." width="820"></a></td></tr></table>

<p><sub><strong>Screenshot 14:</strong> Partition key Query configuration.</sub></p>

The Query returned the two matching songs and reported 0.5 consumed read capacity units. `Healing` was outside the requested key condition and was not evaluated.

<table><tr><td align="center"><a href="images/screenshot-15.png"><img src="images/screenshot-15.png" alt="Screenshot 15: Two songs returned by the artist Query." width="820"></a></td></tr></table>

<p><sub><strong>Screenshot 15:</strong> Two songs returned by the artist Query.</sub></p>

<p align="center"><img src="images/dynamodb-scan-query.svg" alt="Full table Scan compared with partition key Query." width="850"></p>

*Full table Scan compared with partition key Query.*

| Metric | Scan | Partition key Query |
|---|---:|---:|
| Evaluated items | 3 | 2 |
| Returned items | 3 | 2 |
| Console efficiency | 100% | 100% |
| Reported consumed read units | 2 | 0.5 |

The Query reported 75% less read consumption in these specific Console operations. That observed difference is not a general pricing ratio: item sizes, consistency, pagination and how the Console performs requests can affect the result. The efficiency metric is the returned-to-evaluated item ratio, not a universal measure of database performance.

### 4.3 Query with a numeric filter expression

I retained the artist Query and added a filter with `Awards` as the attribute name, Greater than or equal to as the condition, Number as the type and `5` as the value.

<table><tr><td align="center"><a href="images/screenshot-16.png"><img src="images/screenshot-16.png" alt="Screenshot 16: Query with Awards greater than or equal to five." width="820"></a></td></tr></table>

<p><sub><strong>Screenshot 16:</strong> Query with Awards greater than or equal to five.</sub></p>

The Query evaluated both songs associated with Beyonce but returned only `Survivor`, whose Awards value was 10. The read consumption remained 0.5 while the efficiency decreased to 50%.

<table><tr><td align="center"><a href="images/screenshot-17.png"><img src="images/screenshot-17.png" alt="Screenshot 17: Filtered Query results showing one returned item." width="820"></a></td></tr></table>

<p><sub><strong>Screenshot 17:</strong> Filtered Query results showing one returned item.</sub></p>

<p align="center"><img src="images/dynamodb-filter.svg" alt="Filter processing after key-based item evaluation." width="850"></p>

*Filter processing after key-based item evaluation.*

A FilterExpression is evaluated after DynamoDB reads the items satisfying the key condition. It reduces the records delivered to the application but does not reduce the capacity consumed by reading those same records. A filtered response may contain zero items and still have a continuation key if more data remains to be evaluated.

### 4.4 Query using both primary key components

I removed the Awards filter and added an equality condition for the `SongTitle` sort key, using `Survivor`. This addressed an exact-song access pattern rather than an award-count access pattern. Both returned the same song in this dataset, but they represent different business predicates.

<table><tr><td align="center"><a href="images/screenshot-18.png"><img src="images/screenshot-18.png" alt="Screenshot 18: Composite key Query without a filter." width="820"></a></td></tr></table>

<p><sub><strong>Screenshot 18:</strong> Composite key Query without a filter.</sub></p>

The operation evaluated and returned one item, reporting 100% efficiency and 0.5 consumed read capacity units. Because the dataset was small, restricting evaluation to one record did not reduce read consumption further in this case.

<table><tr><td align="center"><a href="images/screenshot-19.png"><img src="images/screenshot-19.png" alt="Screenshot 19: Exact composite key Query result." width="820"></a></td></tr></table>

<p><sub><strong>Screenshot 19:</strong> Exact composite key Query result.</sub></p>

<p align="center"><img src="images/dynamodb-key-condition.svg" alt="Difference between post-read filtering and targeted key evaluation." width="850"></p>

*Difference between post-read filtering and targeted key evaluation.*

| Operation | Key requirement | Typical use |
|---|---|---|
| GetItem | Entire primary key | Retrieve one known item; not executed separately in this implementation. |
| Query | Partition key equality; optional sort key condition | Retrieve related items or a specific range. |
| Scan | No key condition required | Traverse a table or index where targeted access is unavailable. |

> [!IMPORTANT]
> **SAA-C03 Exam Connection:** Query and Scan support filters, but filters do not reduce read units for the same evaluated data. When an access pattern is known, a key condition or appropriate index usually reduces the scope of item evaluation. Attribute projection reduces response size but does not by itself reduce base-table read consumption.

> [!TIP]
> **Knowledge Check — Why did both the filtered Query and exact-key Query consume 0.5 read units?**  
> **Answer:** The items were small enough that both operations fell within the same read-capacity increment.  
> **Reason:** DynamoDB calculates read consumption by evaluated data size and consistency, not solely the number of returned records.

## 05 Creating and Querying a Global Secondary Index

### 5.1 Designing the alternative access pattern

The original key schema efficiently supports artist-based retrieval but cannot directly Query the base table by `AlbumTitle` alone. I introduced an album-centric access path using a Global Secondary Index (GSI) instead of requiring a filtered full-table Scan.

| Feature | Local secondary index (LSI) | Global secondary index (GSI) |
|---|---|---|
| Partition key | Same as base table | Can differ from base table |
| Sort key | Alternative sort key | Optional; can differ |
| Creation | During base table creation only | During or after table creation |
| Consistency | Eventual or strong | Eventual only |
| Capacity | Shares base table throughput | Inherits capacity mode; index capacity/request usage accounted separately |
| Lifecycle | Cannot delete independently | Can delete independently |

<p align="center"><img src="images/dynamodb-secondary-indexes.svg" alt="LSI and GSI key structure comparison." width="850"></p>

*LSI and GSI key structure comparison.*

The LSI is a conceptual design alternative, not a resource created during this implementation. A GSI is sparse: items without the required index key attributes do not appear in that index. Index keys do not need to be unique across base-table items; the base primary key is also projected into the index.

### 5.2 Creating the index

I navigated to **Tables > SY-Music > Indexes**. The initial index inventory showed no vector indexes or global secondary indexes. I chose **Create index** in the Global secondary indexes section.

<table><tr><td align="center"><a href="images/screenshot-20.png"><img src="images/screenshot-20.png" alt="Screenshot 20: Initial index inventory." width="820"></a></td></tr></table>

<p><sub><strong>Screenshot 20:</strong> Initial index inventory.</sub></p>

| Index setting | Configuration |
|---|---|
| Index name | `AlbumTitle-index` |
| Partition key | `AlbumTitle` (String) |
| Sort key | `SongTitle` (String) |
| Capacity mode | On-demand, inherited from the table |
| Maximum table throughput | Copy from base table; no explicit maximum |
| Warm read throughput | Default 12,000 units/second |
| Warm write throughput | Default 4,000 units/second |
| Attribute projections | All |

<table><tr><td align="center"><a href="images/screenshot-21.png"><img src="images/screenshot-21.png" alt="Screenshot 21: Index capacity, warm throughput and projection configuration." width="820"></a></td></tr></table>

<p><sub><strong>Screenshot 21:</strong> Index capacity, warm throughput and projection configuration.</sub></p>

Warm throughput represents capacity immediately available for traffic without needing additional scaling. These defaults are not a commitment to purchase provisioned capacity. Manually increasing warm throughput can incur pre-warming charges; I retained the defaults.

| Projection option | Attributes included |
|---|---|
| Keys only | Base table and index key attributes |
| Include | Keys and selected non-key attributes |
| All | All item attributes |

I selected All projection so that the complete record, including the numeric `Awards` attribute, could be returned directly from the index. This is convenient for the small catalog, although projecting unnecessary attributes can increase storage and index maintenance costs in larger applications.

I submitted the index creation request. The Console displayed Creating status; the configured key attributes and projection were visible in the index inventory. I subsequently observed that it reached Active status and confirmed usability through a successful index Query.

<table><tr><td align="center"><a href="images/screenshot-22.png"><img src="images/screenshot-22.png" alt="Screenshot 22: Successfully submitted GSI creation request." width="820"></a></td></tr></table>

<p><sub><strong>Screenshot 22:</strong> Successfully submitted GSI creation request.</sub></p>

<p align="center"><img src="images/dynamodb-gsi-backfill.svg" alt="Backfilling eligible items into the album-based index." width="850"></p>

*Backfilling eligible items into the album-based index.*

DynamoDB backfills eligible existing items when creating the index and maintains it asynchronously as base-table items change. The base table remains accessible while the GSI is created; the index becomes available for Query once active.

### 5.3 Querying by album title

I opened **Explore table items**, selected Query and `Index - AlbumTitle-index`, and entered `DestinyChilds` as the AlbumTitle partition key value. I used the default projected attributes without a sort key condition or filter.

<table><tr><td align="center"><a href="images/screenshot-23.png"><img src="images/screenshot-23.png" alt="Screenshot 23: Query using the GSI partition key." width="820"></a></td></tr></table>

<p><sub><strong>Screenshot 23:</strong> Query using the GSI partition key.</sub></p>

The index returned `Survivor` with its original Awards value of 10. All four attributes were available because of the projection configuration. The Console reported one evaluated item, one returned item and 0.5 consumed read capacity units.

<table><tr><td align="center"><a href="images/screenshot-24.png"><img src="images/screenshot-24.png" alt="Screenshot 24: Album-based GSI Query result." width="820"></a></td></tr></table>

<p><sub><strong>Screenshot 24:</strong> Album-based GSI Query result.</sub></p>

<p align="center"><img src="images/dynamodb-gsi-access.svg" alt="Alternative key-based retrieval paths through the table and index." width="850"></p>

*Alternative key-based retrieval paths through the table and index.*

### 5.4 Comparing measured retrieval behavior

| Operation | Evaluated | Returned | Efficiency | Reported read consumption |
|---|---:|---:|---:|---:|
| Full Scan | 3 | 3 | 100% | 2 |
| Partition key Query | 2 | 2 | 100% | 0.5 |
| Filtered Query | 2 | 1 | 50% | 0.5 |
| Composite key Query | 1 | 1 | 100% | 0.5 |
| GSI Query | 1 | 1 | 100% | 0.5 |

<p align="center"><img src="images/dynamodb-retrieval-efficiency.svg" alt="Item evaluation and return behavior for the five retrieval operations." width="850"></p>

*Item evaluation and return behavior for the five retrieval operations.*

<p align="center"><img src="images/dynamodb-read-consumption.svg" alt="Observed Console read capacity consumption." width="850"></p>

*Observed Console read capacity consumption.*

The GSI addressed the new album-based access pattern without changing the original artist-based primary key. It also allowed the application to avoid scanning unrelated items. That benefit must be weighed against the additional index storage and writes needed to maintain the projected data.

> [!TIP]
> **Knowledge Check — Can a GSI be queried using strongly consistent reads?**  
> **Answer:** No.  
> **Reason:** DynamoDB maintains GSIs asynchronously, so their reads are eventually consistent. Strongly consistent reads are available for the base table and LSIs when requested.

## 06 Updating Items and Verifying Index Synchronization

I queried the base table using `Artist = Beyonce` and `SongTitle = Survivor` to locate the record I intended to modify.

<table><tr><td align="center"><a href="images/screenshot-25.png"><img src="images/screenshot-25.png" alt="Screenshot 25: Base-table Query identifying the item to update." width="820"></a></td></tr></table>

<p><sub><strong>Screenshot 25:</strong> Base-table Query identifying the item to update.</sub></p>

<table><tr><td align="center"><a href="images/screenshot-26.png"><img src="images/screenshot-26.png" alt="Screenshot 26: Survivor record before modification, with 10 Awards." width="820"></a></td></tr></table>

<p><sub><strong>Screenshot 26:</strong> Survivor record before modification, with 10 Awards.</sub></p>

I opened the item editor, changed the numeric `Awards` value from 10 to 12, and saved the change. Neither the primary key nor the index key was changed.

<table><tr><td align="center"><a href="images/screenshot-27.png"><img src="images/screenshot-27.png" alt="Screenshot 27: Updated Awards value in the item editor." width="820"></a></td></tr></table>

<p><sub><strong>Screenshot 27:</strong> Updated Awards value in the item editor.</sub></p>

I then queried `AlbumTitle-index` using `AlbumTitle = DestinyChilds` again. The index returned the updated value of 12, verifying that the projected non-key attribute had propagated to the index.

<table><tr><td align="center"><a href="images/screenshot-28.png"><img src="images/screenshot-28.png" alt="Screenshot 28: GSI Query returning the updated Awards value." width="820"></a></td></tr></table>

<p><sub><strong>Screenshot 28:</strong> GSI Query returning the updated Awards value.</sub></p>

<p align="center"><img src="images/dynamodb-index-sync.svg" alt="Automatic propagation of the projected attribute update." width="850"></p>

*Automatic propagation of the projected attribute update.*

| Attribute | Before | After |
|---|---|---|
| Artist | Beyonce | Beyonce |
| SongTitle | Survivor | Survivor |
| AlbumTitle | DestinyChilds | DestinyChilds |
| Awards | 10 | 12 |

Applications write to the base table, not directly to the secondary index. Updating an attribute projected into a GSI can consume write units on both the table and the index. A change to an index key can require removal of the old index entry and insertion of a new entry. Because index maintenance is asynchronous, a read immediately after a write may briefly return older data. This exercise verified eventual propagation, not an exact propagation delay.

> [!IMPORTANT]
> **SAA-C03 Exam Connection:** Use a strongly consistent base-table read when the application must observe a successful preceding write immediately. An application reading a GSI must tolerate eventual consistency.

## 07 Querying DynamoDB with PartiQL

PartiQL provides SQL-compatible syntax for interacting with DynamoDB items. The syntax is useful for developers familiar with SQL, but the database retains its NoSQL storage and key-based execution model. Selecting records without a suitable key condition can still result in a Scan.

### 7.1 Base table SELECT

I opened the **PartiQL editor** and executed the following statement.

```sql
SELECT * FROM "SY-Music"
WHERE Artist = 'Beyonce'
```

I verified that both Beyonce songs were returned, including the updated Awards value of 12 for `Survivor`. The Console recorded a completed execution and elapsed time of 83 ms.

<table><tr><td align="center"><a href="images/screenshot-29.png"><img src="images/screenshot-29.png" alt="Screenshot 29: PartiQL base-table SELECT and two returned records." width="820"></a></td></tr></table>

<p><sub><strong>Screenshot 29:</strong> PartiQL base-table SELECT and two returned records.</sub></p>

### 7.2 Secondary index SELECT

I replaced the statement with the following index-targeted query, using the qualified table and index name.

```sql
SELECT * FROM "SY-Music"."AlbumTitle-index"
WHERE AlbumTitle = 'DestinyChilds'
```

The statement returned one song with the expected album title and updated Awards value. The Console reported 852 ms elapsed time.

<table><tr><td align="center"><a href="images/screenshot-30.png"><img src="images/screenshot-30.png" alt="Screenshot 30: PartiQL GSI SELECT and successful result." width="820"></a></td></tr></table>

<p><sub><strong>Screenshot 30:</strong> PartiQL GSI SELECT and successful result.</sub></p>

<p align="center"><img src="images/dynamodb-partiql.svg" alt="PartiQL access patterns through the base table and index." width="850"></p>

*PartiQL access patterns through the base table and index.*

| Statement | Items returned | Observed Console elapsed time |
|---|---:|---:|
| Base table SELECT | 2 | 83 ms |
| GSI SELECT | 1 | 852 ms |

These are single Console observations, not a controlled latency benchmark. They do not show that GSI queries are inherently slower or that DynamoDB's internal request latency was 852 ms. The Console timing may include client, network and other processing overhead.

PartiQL can also express INSERT, UPDATE and DELETE operations, but I used only SELECT in this implementation. Access to PartiQL operations is subject to applicable IAM permissions, and production applications should use parameters rather than concatenating untrusted user input into statements.

> [!TIP]
> **Knowledge Check — Does PartiQL remove the need to design keys?**  
> **Answer:** No.  
> **Reason:** SQL-compatible syntax does not change DynamoDB's underlying access paths or request billing. An inefficient SELECT can still scan the table.

## 08 Monitoring DynamoDB with CloudWatch

I opened **Tables > SY-Music > Monitor** to inspect the CloudWatch metrics generated by the preceding operations. No additional dashboards, alarms or paid Contributor Insights rules were created during this review.

<table><tr><td align="center"><a href="images/screenshot-31.png"><img src="images/screenshot-31.png" alt="Screenshot 31: DynamoDB Monitor tab and CloudWatch read metrics." width="820"></a></td></tr></table>

<p><sub><strong>Screenshot 31:</strong> DynamoDB Monitor tab and CloudWatch read metrics.</sub></p>

### 8.1 Base table read activity

I inspected the last-hour read metrics and successful request counts. The read usage chart showed several short bursts, consistent with the interactive queries performed during the exercise.

| Metric | Observed value or interpretation |
|---|---|
| Time range | Last 1 hour, local time |
| Peak average read usage | Approximately 0.05 units/second |
| Maximum read throughput consumed | Displayed near 0%; no custom maximum was configured |
| Successful read requests | Scan and Query activity visible |
| Read throttling charts | No data available |
| Alarms in alarm state | 0 |

<table><tr><td align="center"><a href="images/screenshot-32.png"><img src="images/screenshot-32.png" alt="Screenshot 32: Base table read usage and successful read requests." width="820"></a></td></tr></table>

<p><sub><strong>Screenshot 32:</strong> Base table read usage and successful read requests.</sub></p>

A chart displaying No data available does not establish a measured count of zero. It indicates that no datapoints were displayed for that metric and time range. Similarly, zero alarms in alarm state does not establish that there were no alarms configured.

### 8.2 Index read and write activity

I reviewed the separate metrics for `AlbumTitle-index`. The index read usage chart reflected retrieval operations, and a short write spike around 20:22 local time was consistent with the projected Awards update. The aggregate graph alone cannot uniquely attribute that datapoint to a specific API call.

| Metric | Observed value |
|---|---|
| Peak average index read usage | Approximately 0.0083 units/second |
| Peak average index write usage | Approximately 0.0167 units/second |
| Read/write throttling charts | No data available |

<table><tr><td align="center"><a href="images/screenshot-33.png"><img src="images/screenshot-33.png" alt="Screenshot 33: GSI read and write consumption graphs." width="820"></a></td></tr></table>

<p><sub><strong>Screenshot 33:</strong> GSI read and write consumption graphs.</sub></p>

<p align="center"><img src="images/dynamodb-monitoring.svg" alt="CloudWatch monitoring for the table and GSI." width="850"></p>

*CloudWatch monitoring for the table and GSI.*

### 8.3 Production monitoring considerations

| CloudWatch metric | Architectural use |
|---|---|
| `ConsumedReadCapacityUnits` | Observe read consumption and changing workload patterns. |
| `ConsumedWriteCapacityUnits` | Monitor write consumption, including index maintenance. |
| `SuccessfulRequestLatency` | Measure service-side successful request processing time. |
| `ReadThrottleEvents` / `WriteThrottleEvents` | Investigate throttled events and capacity or key-range issues. |
| `SystemErrors` | Detect service-side errors. |

On-demand mode adapts capacity but does not eliminate throttling risks. Hot partition keys, service limits, configured maximum throughput, and sudden demand changes can all affect request processing. Production architectures should monitor table and index usage separately, use exponential backoff with jitter for retriable requests, and consider alarms for sustained throttling and unusual error rates.

> [!NOTE]
> **Key takeaway:** CloudWatch provides a service-level view of capacity and health; application-side measurements are still needed for end-to-end performance analysis.

## 09 Reviewing Backup and Recovery Settings

I inspected the DynamoDB account-level Backups page. Advanced features with AWS Backup were already activated in the selected account and Region, but the page listed no backups. I did not change this shared backup setting.

<table><tr><td align="center"><a href="images/screenshot-34.png"><img src="images/screenshot-34.png" alt="Screenshot 34: Account-level backup settings and empty backup inventory." width="820"></a></td></tr></table>

<p><sub><strong>Screenshot 34:</strong> Account-level backup settings and empty backup inventory.</sub></p>

I then opened the **Backups** tab of `SY-Music`. Point-in-time recovery was Off and no on-demand backups were listed. I retained those settings because the catalog contained disposable sample data.

<table><tr><td align="center"><a href="images/screenshot-35.png"><img src="images/screenshot-35.png" alt="Screenshot 35: Table-level PITR status and backup inventory." width="820"></a></td></tr></table>

<p><sub><strong>Screenshot 35:</strong> Table-level PITR status and backup inventory.</sub></p>

| Recovery mechanism | Point-in-time recovery (PITR) | On-demand backup |
|---|---|---|
| Backup method | Continuous | Discrete backup operation |
| Recovery window | Configurable from 1 to 35 days | Backup creation point |
| Retention | Configured rolling window | Until deleted or expired under an applicable backup policy |
| Restore destination | New table | New table |
| Use case | Recover from unintended modifications or deletions | Long-term retention and recovery checkpoints |

<p align="center"><img src="images/dynamodb-recovery.svg" alt="Continuous recovery window compared with discrete backup points." width="850"></p>

*Continuous recovery window compared with discrete backup points.*

PITR and on-demand backups incur separate charges. Restoring creates a new table rather than overwriting an existing table. The account-level AWS Backup integration setting does not by itself enable PITR or create a backup plan. This exercise reviewed the configuration only; no backup or restore operation was performed.

> [!TIP]
> **Knowledge Check — Which recovery mechanism would you select to recover from a mistaken write yesterday?**  
> **Answer:** PITR, provided it was enabled and the desired point falls inside its retention window.  
> **Reason:** PITR offers recovery points within the continuous window rather than requiring a manual backup taken immediately before the incident.

## 10 Resource Cleanup and Verification

After completing the retrieval, index, update and monitoring exercises, I selected `SY-Music` in the table inventory. Deletion protection was Off, and the table contained only the temporary music dataset.

<table><tr><td align="center"><a href="images/screenshot-36.png"><img src="images/screenshot-36.png" alt="Screenshot 36: Selection of SY-Music for deletion." width="820"></a></td></tr></table>

<p><sub><strong>Screenshot 36:</strong> Selection of SY-Music for deletion.</sub></p>

The table list displayed zero indexes at that point, despite earlier successful GSI operations; I did not perform or verify a separate index deletion. Deleting a base table removes any remaining associated indexes. The displayed table size is not a precise real-time billing measurement.

I selected Delete, retained the checked option to remove associated CloudWatch alarms, left the option to create an on-demand backup unchecked and entered `confirm`. No recovery copy was needed for the disposable data.

<table><tr><td align="center"><a href="images/screenshot-37.png"><img src="images/screenshot-37.png" alt="Screenshot 37: Table deletion confirmation and backup option." width="820"></a></td></tr></table>

<p><sub><strong>Screenshot 37:</strong> Table deletion confirmation and backup option.</sub></p>

> [!CAUTION]
> Deleting a DynamoDB table destroys its data and dependent secondary indexes. Before deleting a production table, verify its ownership, retention requirements, backup coverage and recovery plan.

The deletion request succeeded and the final table inventory returned to zero tables in `us-east-1`.

<table><tr><td align="center"><a href="images/screenshot-38.png"><img src="images/screenshot-38.png" alt="Screenshot 38: Successful table deletion and empty inventory." width="820"></a></td></tr></table>

<p><sub><strong>Screenshot 38:</strong> Successful table deletion and empty inventory.</sub></p>

<p align="center"><img src="images/dynamodb-cleanup.svg" alt="Table and dependent resource cleanup." width="850"></p>

*Table and dependent resource cleanup.*

| Resource | Final state |
|---|---|
| `SY-Music` | Deleted; zero tables verified in the Region |
| `AlbumTitle-index` | No remaining index with the deleted table |
| Three song items | Deleted with the table |
| PITR | Not enabled |
| On-demand backups | None created |
| CloudWatch alarms | Deletion option selected; no separate alarm inventory checked |
| CloudWatch historical metrics | Retained according to normal CloudWatch retention |
| Account-level AWS Backup integration | Left unchanged |

## 11 AWS Cost Estimate — Monthly Usage Scenario

DynamoDB on-demand pricing is based on consumed requests and stored data rather than a fixed hourly compute instance. The base table and GSI incur separate read, write and storage consumption. To understand the operating cost of this architecture, the following hypothetical scenario assumes 730 hours of continuous availability in `us-east-1` with a larger dataset than the exercise. Rates are from the [official DynamoDB pricing page](https://aws.amazon.com/dynamodb/pricing/), checked November 29, 2026, before applicable free allowances, promotional credits or taxes.

| Cost component | Assumed usage | Rate | Estimated cost |
|---|---:|---:|---:|
| Base table reads | 100,000 RRUs | $0.125/million | $0.01250 |
| Base table writes | 100,000 WRUs | $0.625/million | $0.06250 |
| GSI reads | 50,000 RRUs | $0.125/million | $0.00625 |
| GSI writes | 100,000 WRUs | $0.625/million | $0.06250 |
| Base storage | 0.10 GB-month | $0.25/GB-month | $0.02500 |
| GSI storage | 0.10 GB-month | $0.25/GB-month | $0.02500 |
| AWS-owned encryption | Included | — | $0.00 |
| PITR and backups | Not configured | — | $0.00 |
| **Estimated monthly total** | | | **$0.19375 (~$0.19)** |

<p align="center"><img src="images/dynamodb-monthly-cost.svg" alt="Hypothetical monthly operating cost distribution." width="850"></p>

*Hypothetical monthly operating cost distribution.*

The example assumes every modeled base-table write generates one index write unit; actual index consumption depends on projected attributes, item sizes and whether index keys change. Eligible Standard storage may be covered by the applicable free allowance. No paid monitoring resources, manually increased warm throughput, exports, global table replication or cross-Region data transfers are included in the example.

The actual table existed for approximately 2 hours and 12 minutes, contained only three small items and was deleted after testing. Charges should be minimal. The complete billed request count and storage consumption were not independently measured; the monthly scenario is not an actual bill.

## 12 SAA-C03 Review and Production Design

### 12.1 Architectural decision guide

| Requirement | Recommended consideration |
|---|---|
| Intermittent or unpredictable requests | On-demand capacity and monitoring |
| Predictable high sustained throughput | Evaluate provisioned capacity with auto scaling and pricing |
| Query known partition key | Query operation, optionally with a sort key condition |
| Retrieve exactly one known key | GetItem |
| Query by an alternate attribute | Design a GSI around that access pattern |
| Same partition key but alternate ordering | Consider an LSI at table creation |
| Immediate read-after-write requirement | Strongly consistent read on the base table, where applicable |
| Cross-Region resilience | Evaluate DynamoDB global tables; replication was not configured here |
| Recovery from accidental writes | Enable PITR with appropriate retention |
| Long-term retention | Backup policy and restore testing |
| Excessive repeated reads | Evaluate caching, including DAX for suitable workloads; not implemented here |
| Event-driven processing of item changes | DynamoDB Streams and Lambda where appropriate; not implemented here |

### 12.2 Knowledge check

**Q1. Why is the artist partition key required for the original table Query?**  
**Answer:** DynamoDB uses equality on the partition key to select the relevant item collection.  
**Reason:** `AlbumTitle` is not the base table partition key, so a direct base-table Query by that attribute alone is not supported.

**Q2. Why did adding the Awards filter not reduce the consumed capacity?**  
**Answer:** DynamoDB evaluated the matching items before applying the filter.  
**Reason:** The charge is based on evaluated item data, not only the items remaining in the response.

**Q3. Why was the GSI able to return the Awards attribute?**  
**Answer:** The index projected All attributes.  
**Reason:** DynamoDB included the non-key attribute in its maintained index representation.

**Q4. Why can a GSI add costs even if it is rarely queried?**  
**Answer:** Storage and index maintenance writes can still be incurred.  
**Reason:** DynamoDB maintains the projected data when relevant base-table changes occur.

**Q5. Why is the 852 ms PartiQL Console result not a service-latency benchmark?**  
**Answer:** It is one elapsed measurement from an interactive Console operation.  
**Reason:** Client/network overhead, request execution path and timing variability prevent attributing that entire interval to DynamoDB's internal processing.

**Q6. Should a table containing business-critical data be deleted without PITR or a verified backup?**  
**Answer:** No, unless the organization has explicitly approved irreversible removal and satisfied retention requirements.  
**Reason:** An absent recovery mechanism can make data loss permanent. The temporary sample dataset did not require preservation.

### 12.3 Technical conclusions

I demonstrated that DynamoDB retrieval behavior is fundamentally determined by the key schema. The filtered and composite-key queries returned the same record but evaluated different sets of items. The GSI supported an independent album-based access pattern and automatically reflected the base-table update. CloudWatch exposed consumption metrics for both resources, reinforcing that the index is a separately accounted access path rather than a free query abstraction.

For a production music catalog, I would validate expected query patterns and traffic distribution before choosing the primary key, project only necessary index attributes, define least-privilege IAM permissions, and configure appropriate recovery and monitoring controls. A very popular artist could receive disproportionate traffic, so workload tests and key distribution analysis would be necessary before treating the sample design as a production architecture.

## Technical Competencies

| Competency | Demonstrated implementation |
|---|---|
| DynamoDB deployment | Created and removed an on-demand table. |
| NoSQL modeling | Defined composite keys and typed flexible attributes. |
| Retrieval optimization | Compared Scan, Query, key conditions and filters using measured results. |
| Secondary indexing | Created and queried an album-based GSI. |
| Data consistency | Verified projected attribute propagation after an item update. |
| SQL-compatible access | Executed PartiQL SELECT against both access paths. |
| Security and encryption | Selected AWS-owned encryption; reviewed key management alternatives. |
| Observability | Interpreted base-table and GSI CloudWatch graphs. |
| Recovery and cost management | Reviewed PITR and backup status, estimated costs and verified table deletion. |

### Skills Matrix

| Technical area | Hands-on scope |
|---|---|
| Database administration | Table creation, tags, data insertion, updates, deletion |
| Data architecture | Composite primary keys, access patterns, secondary index projections |
| Performance analysis | Item evaluation counts, read consumption, limitations of observed timing |
| Cloud operations | CloudWatch metric review and resource lifecycle management |
| Security and resilience | Encryption configuration and recovery review (no restore or IAM policy tests performed) |

## AWS Documentation

- [Amazon DynamoDB developer guide](https://docs.aws.amazon.com/amazondynamodb/latest/developerguide/Introduction.html)
- [Primary keys and core components](https://docs.aws.amazon.com/amazondynamodb/latest/developerguide/HowItWorks.CoreComponents.html)
- [On-demand capacity mode](https://docs.aws.amazon.com/amazondynamodb/latest/developerguide/on-demand-capacity-mode.html)
- [Warm throughput](https://docs.aws.amazon.com/amazondynamodb/latest/developerguide/warm-throughput.html)
- [Encryption at rest](https://docs.aws.amazon.com/amazondynamodb/latest/developerguide/EncryptionAtRest.html)
- [Query API](https://docs.aws.amazon.com/amazondynamodb/latest/APIReference/API_Query.html)
- [Scan operations](https://docs.aws.amazon.com/amazondynamodb/latest/developerguide/Scan.html)
- [Global secondary indexes](https://docs.aws.amazon.com/amazondynamodb/latest/developerguide/GSI.html)
- [Managing global secondary indexes](https://docs.aws.amazon.com/amazondynamodb/latest/developerguide/GSI.OnlineOps.html)
- [DynamoDB read consistency](https://docs.aws.amazon.com/amazondynamodb/latest/developerguide/HowItWorks.ReadConsistency.html)
- [PartiQL for DynamoDB](https://docs.aws.amazon.com/amazondynamodb/latest/developerguide/ql-reference.html)
- [DynamoDB metrics and dimensions](https://docs.aws.amazon.com/amazondynamodb/latest/developerguide/metrics-dimensions.html)
- [Backup and restore](https://docs.aws.amazon.com/amazondynamodb/latest/developerguide/Backup-and-Restore.html)
- [DynamoDB pricing](https://aws.amazon.com/dynamodb/pricing/)
