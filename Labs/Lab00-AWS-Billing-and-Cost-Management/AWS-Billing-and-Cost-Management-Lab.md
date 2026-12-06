![AWS Training — Lab 00: Billing and Cost Management](../../assets/billing-cost-management-banner.svg)

# AWS Billing, Budgets & Cost Management
**FINOPS / AWS BILLING / AWS BUDGETS / COST ANOMALY DETECTION / COST ALLOCATION**

As I progressed through my AWS Solutions Architect training and gained hands-on experience with different AWS services, I realized that one of the first things anyone working with cloud infrastructure should establish is a reliable way to monitor and manage costs.

AWS makes it incredibly easy to provision resources within minutes. However, that same convenience can lead to unexpected expenses if resources are left running after completing an activity. Forgetting to terminate an EC2 instance, remove an RDS database, delete an Elastic Load Balancer, release an unused public IPv4 address, or remove a NAT Gateway can result in unnecessary charges. Services such as Amazon SageMaker, particularly active inference endpoints and training workloads, can also generate significant costs if they are not managed carefully. Even unused EBS volumes and snapshots can continue generating storage charges after the associated instances have been terminated.

For this reason, I believe that **before beginning any AWS hands-on activity, it is important to establish financial monitoring and budget controls.** Understanding how to build cloud infrastructure is essential, but understanding how to manage its operating costs is equally important.

I decided to include this activity as **Lab 00** in my AWS Training portfolio so that anyone following my learning journey can establish a cost-management foundation before provisioning their first cloud resources.

After reviewing my account's existing expenditure, I began by creating a customized, recurring monthly budget using AWS Budgets and configuring an email notification threshold to provide advance warning before reaching my spending target.

I then implemented AWS Cost Anomaly Detection to complement budget-based monitoring by automatically identifying unusual service-level spending patterns. I also explored AWS Free Tier utilization, Cost Explorer, and cost allocation tags to understand how cloud engineers monitor, investigate, and organize infrastructure expenditure.

Although these financial controls do not automatically prevent all unexpected charges, they provide valuable visibility and an opportunity to take corrective action.

My goal was not simply to reduce my AWS training expenses, but to develop the cost-conscious mindset required of a professional Cloud Engineer and Solutions Architect. This approach directly supports the **Cost Optimization pillar of the AWS Well-Architected Framework** and establishes a foundation that I can carry forward into future cloud implementations and capstone projects.

## Contents

- [01 Purpose, Architecture and Billing Baseline](#01-purpose-architecture-and-billing-baseline)
- [02 Creating a Recurring AWS Cost Budget](#02-creating-a-recurring-aws-cost-budget)
- [03 Configuring AWS Cost Anomaly Detection](#03-configuring-aws-cost-anomaly-detection)
- [04 Reviewing Free Tier Utilization](#04-reviewing-free-tier-utilization)
- [05 Understanding Cost Allocation Tags](#05-understanding-cost-allocation-tags)
- [06 Final Financial Monitoring Verification](#06-final-financial-monitoring-verification)
- [07 Operational Practices, Cost Considerations and Retention](#07-operational-practices-cost-considerations-and-retention)
- [08 SAA-C03 Review and Technical Competencies](#08-saa-c03-review-and-technical-competencies)

## Architecture Highlight

The following diagram represents the financial controls configured during this activity. The two monitoring services consume billing data independently; neither sits in the application request path. Email notification delivery was configured but not exercised by deliberately incurring charges.

<table><tr><td align="center"><a href="images/financial-monitoring-architecture.svg"><img src="images/financial-monitoring-architecture.svg" alt="Implemented financial monitoring architecture with the recurring budget, service monitor and email notification paths." width="900"></a></td></tr></table>

<p><sub><strong>Infographic:</strong> Implemented financial monitoring architecture with the recurring budget, service monitor and email notification paths. The anomaly trend is illustrative.</sub></p>

```mermaid
flowchart TD
    U["AWS resource usage"] --> B["Billing and cost data"]
    B --> C["AWS Budgets: $20 monthly"]
    B --> D["Cost Anomaly Detection: AWS-managed service monitor"]
    C -->|"Actual cost > 80%"| E["Budget email alert"]
    D -->|"Detected anomaly impact ≥ $1"| F["Daily email summary"]
    E --> G["Administrator investigation"]
    F --> G
    B -.-> H["Cost Explorer: reviewed only"]
    G -.-> I["Manual corrective action if required"]
```

---

## 01 Purpose, Architecture and Billing Baseline

### 1.1 Purpose and Objectives

My objective was to establish persistent, notification-based cost controls for the training account rather than rely on resource cleanup alone. I configured a monthly spending target and a complementary anomaly monitor; these mechanisms address different financial risks.

| Objective | Implementation |
| --- | --- |
| Establish a cost baseline | Reviewed Billing Home summary and initial cost monitor panel. |
| Monitor planned spending | Created a fixed $20 recurring monthly cost budget. |
| Receive early warning | Configured one actual-cost email alert above 80% ($16). |
| Detect unusual expenditure | Created an AWS-managed service-level anomaly monitor. |
| Monitor anomalous impact | Attached a daily email subscription with a $1 threshold. |
| Review free usage | Examined current and forecasted Free Tier utilization. |
| Prepare project cost tracking | Reviewed tag keys and activation status without modifying them. |

### 1.2 Understanding AWS Cost Management

| Service | Technical purpose | Example |
| --- | --- | --- |
| AWS Billing | Account charges and billing summary | Review month-to-date expenditure. |
| AWS Budgets | Track costs or usage against defined targets | Notify when actual spending exceeds 80% of a budget. |
| Cost Explorer | Analyze cost and usage data by dimensions | Identify service, Region, and usage-type cost drivers. |
| Cost Anomaly Detection | Identify unexpected spending patterns | Detect an unusual increase in a service's cost. |
| Free Tier | Track eligible usage allowances | Compare actual and forecasted utilization. |
| Cost allocation tags | Organize eligible cost data by resource metadata | Group expenditure by project. |
| Budget actions | Apply selected supported responses to thresholds | Restrict certain provisioning or stop eligible resources. |

AWS Budgets and anomaly monitoring are complementary, not substitutes for an enforced spending ceiling. Billing reports and notifications are based on processed cost data and are not instantaneous. The standard cost management controls in this activity do not automatically shut down resources.

<table><tr><td align="center"><a href="images/cost-management-layers.svg"><img src="images/cost-management-layers.svg" alt="Cost analysis, planned-spending monitoring and unexpected-spending detection serve different purposes." width="900"></a></td></tr></table>

<p><sub><strong>Infographic:</strong> Cost analysis, planned-spending monitoring and unexpected-spending detection serve different purposes.</sub></p>

### 1.3 Reviewing the Billing Dashboard

I opened **Billing and Cost Management → Home** in the AWS Management Console. The console uses global billing information rather than the regional resource inventory used in earlier exercises.

| Metric | Observed value | Interpretation |
| --- | --- | --- |
| December 2026 month-to-date cost | $1.31 | Recorded expenditure at capture time. |
| November 1–5 expenditure | $1.44 | Equivalent prior-month comparison period. |
| Change from previous equivalent period | −9% | Console-reported comparison. |
| Forecasted December expenditure | $2.83 | Estimated full-month cost. |
| November total cost | $2.75 | Previous month's recorded total. |
| Active budgets | 1 | Existing configuration, not created in this activity. |
| Cost anomaly monitor | Setup required | No monitor configured at the baseline. |

The historical breakdown showed several services, including EC2, VPC, SageMaker and Global Accelerator. It was useful for identifying cost drivers at a high level, but did not establish the individual resources responsible for each charge. A forecast is an estimate, not an invoice. Billing Home summary metrics exclude credits and refunds, as described in the [AWS Billing Home guide](https://docs.aws.amazon.com/awsaccountbilling/latest/aboutv2/view-billing-dashboard.html).

<table><tr><td align="center"><a href="images/screenshot-01.png"><img src="images/screenshot-01.png" alt="Reviewing the billing dashboard to establish a spending baseline and identify existing financial monitoring controls." width="900"></a></td></tr></table>

<p><sub><strong>Screenshot 01:</strong> Reviewing the billing dashboard to establish a spending baseline and identify existing financial monitoring controls.</sub></p>

<table><tr><td align="center"><a href="images/billing-baseline.svg"><img src="images/billing-baseline.svg" alt="Initial observed spending and financial monitoring status before creating the new controls." width="900"></a></td></tr></table>

<p><sub><strong>Infographic:</strong> Initial observed spending and financial monitoring status before creating the new controls.</sub></p>

> [!IMPORTANT]
> **SAA-C03 EXAM CONNECTION** — Cost Explorer is for analysis; AWS Budgets is for defined spending or usage targets; Cost Anomaly Detection identifies unexpected patterns. These tools are often used together.

> [!TIP]
> **Knowledge check:** Does a month-to-date cost of $1.31 guarantee a bill of $1.31? **Answer:** No. New usage, credits, refunds and other billing adjustments can affect final charges; forecasts are estimates.

---

## 02 Creating a Recurring AWS Cost Budget

### 2.1 Selecting the Budget Type

I navigated to **Billing and Cost Management → Budgets → Create budget**, selected **Customize (advanced)**, and chose **Cost budget**. Advanced setup lets me control the scope, budget period, alert conditions and optional actions instead of relying on template defaults. I retained the Primary View to monitor account-level cost data.

| Budget type | Purpose |
| --- | --- |
| Cost budget | Tracks monetary expenditure against a defined amount. |
| Usage budget | Tracks resource usage such as instance-hours. |
| Savings Plans budget | Monitors Savings Plans coverage or utilization. |
| Reservation budget | Monitors reservation coverage or utilization. |
| AI cost budget | Specialized AI expenditure monitoring, visible as an additional option in the console. |

The standard cost budget matched the objective of general account-wide monitoring. The AI-specific budget was not selected.

| Setting | Selected value |
| --- | --- |
| Budget setup | Customize (advanced) |
| Billing view type | Primary view |
| Billing view | Primary View |
| Budget type | Cost budget |

<table><tr><td align="center"><a href="images/screenshot-02.png"><img src="images/screenshot-02.png" alt="Selecting an advanced cost budget to configure account-wide spending monitoring." width="900"></a></td></tr></table>

<p><sub><strong>Screenshot 02:</strong> Selecting an advanced cost budget to configure account-wide spending monitoring.</sub></p>

### 2.2 Setting the Budget Amount and Period

After selecting **Next**, I entered `SY-AWS-Training-Monthly-Budget` as the budget name. I kept the existing budget intact and created a separate recurring monitoring configuration.

<table><tr><td align="center"><a href="images/screenshot-03.png"><img src="images/screenshot-03.png" alt="Defining a dedicated budget for ongoing financial monitoring of the training environment." width="900"></a></td></tr></table>

<p><sub><strong>Screenshot 03:</strong> Defining a dedicated budget for ongoing financial monitoring of the training environment.</sub></p>

I selected a fixed monthly target rather than an auto-adjusting amount. This provides a predictable baseline for my training and future project expenditure. The $20 value is a chosen financial target, not an infrastructure sizing estimate or hard account limit.

| Setting | My configuration | Technical rationale |
| --- | --- | --- |
| Period | Monthly | Aligns monitoring with monthly billing periods. |
| Renewal type | Recurring | Continues across future periods without manual recreation. |
| Start month | December 2026 | Begins monitoring the current billing period. |
| Budgeting method | Fixed | Uses the same target each month. |
| Budget amount | $20.00 | Provides a defined training spending target. |
| End date | None | Retains the monitoring configuration indefinitely until changed. |

A planned budget can specify different future amounts, while auto-adjusting budgets use historical spending to establish targets. An expiring budget is appropriate for a time-limited initiative. In this activity the fixed recurring configuration was the intended approach.

<table><tr><td align="center"><a href="images/screenshot-04.png"><img src="images/screenshot-04.png" alt="Establishing a fixed recurring monthly spending target to maintain consistent monitoring across billing periods." width="900"></a></td></tr></table>

<p><sub><strong>Screenshot 04:</strong> Establishing a fixed recurring monthly spending target to maintain consistent monitoring across billing periods.</sub></p>

### 2.3 Defining Cost Scope and Aggregation

I selected **All AWS services (Recommended)** so the budget would not unintentionally exclude spending from a newly used service. I retained unblended costs as the aggregation basis and applied two resource tags for organization.

| Setting | Observed value |
| --- | --- |
| Scope | All AWS services |
| Aggregate costs by | Unblended costs |
| `Project` | `SY-AWS-Training` |
| `Purpose` | `CostManagement` |

These tags label the budget resource itself; they do not filter the expenditure monitored by it. A project-specific budget would require an appropriate billing view or scope filter, such as an activated cost allocation tag.

| Aggregation method | Interpretation |
| --- | --- |
| Unblended | Uses applicable usage rates without averaging rates across linked accounts. |
| Blended | Uses averaged rates for applicable consolidated billing usage. |
| Amortized | Spreads eligible commitment fees across their applicable periods. |
| Net unblended / net amortized | Reflects applicable discounts on the respective cost basis. |

Cost basis and charge-type filters affect comparisons between reports. See [creating a cost budget](https://docs.aws.amazon.com/cost-management/latest/userguide/create-cost-budget.html) for available settings.

<table><tr><td align="center"><a href="images/screenshot-05.png"><img src="images/screenshot-05.png" alt="Defining the account-wide budget scope and cost aggregation method, with tags to organize the budget resource." width="900"></a></td></tr></table>

<p><sub><strong>Screenshot 05:</strong> Defining the account-wide budget scope and cost aggregation method, with tags to organize the budget resource.</sub></p>

### 2.4 Configuring Actual-Cost Email Alerts

I configured one alert at 80% of the budgeted amount, using actual costs as the trigger. The selected threshold was lower than the full monthly target so I could investigate expenditure before reaching $20. Email was sufficient for this individual account; I did not configure an SNS topic or forecasted-cost alert.

| Alert parameter | Observed configuration |
| --- | --- |
| Threshold | 80% of budgeted amount |
| Trigger | Actual costs |
| Notification | Email (address redacted in screenshots) |
| SNS | Not configured |
| Forecast alert | Not configured |
| Calculated threshold | $20 × 0.80 = $16 |
| Nominal warning margin | $20 − $16 = $4 |

An actual-cost alert evaluates recorded spending, whereas a forecast alert evaluates projected spending. The $4 margin is not guaranteed reaction time: usage charges can accrue faster than billing data is processed.

<table><tr><td align="center"><a href="images/screenshot-06.png"><img src="images/screenshot-06.png" alt="Configuring an actual-cost alert to provide warning before reaching the monthly spending target." width="900"></a></td></tr></table>

<p><sub><strong>Screenshot 06:</strong> Configuring an actual-cost alert to provide warning before reaching the monthly spending target.</sub></p>

<table><tr><td align="center"><a href="images/budget-threshold.svg"><img src="images/budget-threshold.svg" alt="Configured $20 monthly target, $16 actual-cost threshold and nominal $4 warning margin." width="900"></a></td></tr></table>

<p><sub><strong>Infographic:</strong> Configured $20 monthly target, $16 actual-cost threshold and nominal $4 warning margin.</sub></p>

### 2.5 Reviewing Optional Budget Actions

I reviewed the optional **Attach actions** stage and continued with zero actions attached. Notification-based monitoring was sufficient for this exercise and avoids unexpected automatic interruptions during training or demonstrations.

| Optional action | Practical purpose |
| --- | --- |
| IAM policy | Restrict selected operations according to configured permissions. |
| Service control policy (SCP) | Apply restrictions in supported AWS Organizations scenarios. |
| EC2 or RDS stop action | Stop selected supported resources. |
| Manual approval | Require an authorized person to approve an action. |
| Automatic execution | Run the configured supported action when its condition is met. |

Actions require appropriate permissions and configuration. They do not guarantee that every charge stops. Stopped resources may continue incurring storage or other associated charges. No action was configured or tested in this activity.

<table><tr><td align="center"><a href="images/screenshot-07.png"><img src="images/screenshot-07.png" alt="Reviewing optional budget actions and retaining notification-based monitoring without automatic resource intervention." width="900"></a></td></tr></table>

<p><sub><strong>Screenshot 07:</strong> Reviewing optional budget actions and retaining notification-based monitoring without automatic resource intervention.</sub></p>

### 2.6 Reviewing and Creating the Budget

I reviewed the selected budget type, monthly amount, recurring period, resource tags and actual-cost threshold. I then created the budget and confirmed the success notification and healthy status in the Budgets inventory.

<table><tr><td align="center"><a href="images/screenshot-08.png"><img src="images/screenshot-08.png" alt="Reviewing the monthly budget, actual-cost threshold and resource tags before creation." width="900"></a></td></tr></table>

<p><sub><strong>Screenshot 08:</strong> Reviewing the monthly budget, actual-cost threshold and resource tags before creation.</sub></p>

<table><tr><td align="center"><a href="images/screenshot-09.png"><img src="images/screenshot-09.png" alt="Verifying successful creation of the monthly cost budget and its initial healthy status." width="900"></a></td></tr></table>

<p><sub><strong>Screenshot 09:</strong> Verifying successful creation of the monthly cost budget and its initial healthy status.</sub></p>

### 2.7 Verifying Budget Health and Email Eligibility

I opened the new budget details to verify the configured amount and alert status. The console reported the following immediately after creation:

| Metric or setting | Observed result |
| --- | --- |
| Health status | Healthy |
| Threshold status | OK |
| Monthly budget | $20.00 |
| Recorded actual cost | $0.00 |
| Forecasted cost | $1.53 |
| Displayed forecasted utilization | 7.63% |
| Start date | 2026-12-01 |
| Alert | Actual cost > 80% |
| Email recipient status | Active (legacy) |
| Email verification summary | 0/1 email verified |
| Budget actions | None |

The console's email notification banner stated that recipients added on or after September 30, 2026 must verify their addresses. This recipient was displayed as **Active (legacy)** with no action available. AWS documents this legacy status as eligible to continue receiving alerts without new verification. I did not trigger an actual budget notification to test delivery.

The newly created budget showed $0.00 actual cost and $1.53 forecast, while Billing Home displayed $1.31 actual and $2.83 forecast. These are separate observed snapshots. Timing and cost-basis differences are plausible explanations, but I did not establish the exact cause. The discrepancy does not demonstrate that prior charges disappeared. See [email recipient verification](https://docs.aws.amazon.com/cost-management/latest/userguide/budgets-email-recipients.html) and [AWS Budgets](https://docs.aws.amazon.com/cost-management/latest/userguide/budgets-managing-costs.html).

<table><tr><td align="center"><a href="images/screenshot-10.png"><img src="images/screenshot-10.png" alt="Validating the budget amount, threshold status, forecast and legacy email recipient eligibility." width="900"></a></td></tr></table>

<p><sub><strong>Screenshot 10:</strong> Validating the budget amount, threshold status, forecast and legacy email recipient eligibility.</sub></p>

<table><tr><td align="center"><a href="images/budget-health.svg"><img src="images/budget-health.svg" alt="Initial budget health metrics as displayed by the newly created budget." width="900"></a></td></tr></table>

<p><sub><strong>Infographic:</strong> Initial budget health metrics as displayed by the newly created budget.</sub></p>

> [!IMPORTANT]
> **SAA-C03 EXAM CONNECTION** — A standard cost budget is a monitoring threshold, not a hard spending cap. Even optional budget actions affect only the operations or resources selected. Billing and alert delays can allow charges to exceed a target.

> [!TIP]
> **Knowledge check:** Which alert should I use if I want warning based on projected month-end expenditure? **Answer:** Forecasted cost. The configured alert in this exercise uses actual costs instead, so it evaluates recorded accumulated expenditure.

---

## 03 Configuring AWS Cost Anomaly Detection

### 3.1 Purpose and Detection Model

I opened **Billing and Cost Management → Cost Anomaly Detection** to establish a complementary control. Instead of comparing cumulative charges with a fixed monthly target, anomaly detection uses spending patterns to identify unusual cost behavior. This can reveal unexpected costs before the general budget threshold is reached.

AWS Cost Anomaly Detection analyzes processed net unblended cost data. Detection depends on billing data and historical patterns; a new service requires sufficient history (AWS documents 10 days of historical usage for new service subscriptions). Detection can take up to 24 hours after usage, so it should not be treated as immediate fraud prevention or a hard cost limit. See [detecting unusual spend](https://docs.aws.amazon.com/cost-management/latest/userguide/manage-ad.html).

<table><tr><td align="center"><a href="images/screenshot-11.png"><img src="images/screenshot-11.png" alt="Accessing Cost Anomaly Detection to establish automated analysis of unexpected expenditure." width="900"></a></td></tr></table>

<p><sub><strong>Screenshot 11:</strong> Accessing Cost Anomaly Detection to establish automated analysis of unexpected expenditure.</sub></p>

<table><tr><td align="center"><a href="images/budget-vs-anomaly.svg"><img src="images/budget-vs-anomaly.svg" alt="Conceptual contrast between a fixed budget threshold and an unexpected spending spike." width="900"></a></td></tr></table>

<p><sub><strong>Infographic:</strong> Conceptual contrast between a fixed budget threshold and an unexpected spending spike.</sub></p>

### 3.2 Reviewing the Anomaly Dashboard

I reviewed the initial dashboard. The month-to-date spend was $1.31, the detected anomaly count was zero, and the cost impact field had no value. Because no cost monitor was configured at this stage, the absence of reported anomalies was not evidence that every previous cost was normal.

| Dashboard tab | Purpose |
| --- | --- |
| Detected anomalies | Shows identified anomalies and financial impact. |
| Cost monitors | Defines which cost dimensions are analyzed. |
| Alert subscriptions | Defines notification thresholds, frequency and recipients. |

The available investigation dimensions included severity, assessment, service, usage type, Region, account, monitor type and anomaly ID. These are useful for narrowing a cost investigation to its likely cause. I did not have an actual anomaly to investigate.

<table><tr><td align="center"><a href="images/screenshot-12.png"><img src="images/screenshot-12.png" alt="Reviewing the initial anomaly dashboard and investigation dimensions before creating a cost monitor." width="900"></a></td></tr></table>

<p><sub><strong>Screenshot 12:</strong> Reviewing the initial anomaly dashboard and investigation dimensions before creating a cost monitor.</sub></p>

### 3.3 Creating an AWS-Managed Service Monitor

I opened **Cost monitors → Create monitor**, selected **Managed by AWS**, and chose the **AWS Services** dimension. This monitors supported service spending independently instead of requiring manually maintained selections. Individual analysis can make a service-level increase visible even when overall account spending remains low.

| Monitor method | Behavior |
| --- | --- |
| Managed by AWS | Automatically analyzes available values of the selected dimension independently. |
| Customer managed | Analyzes selected custom values together. |

| Dimension | Typical use case |
| --- | --- |
| AWS Services | Independent service-level cost monitoring. |
| Linked Account | Identify unexpected expenditure by member account. |
| Cost Category | Monitor business-defined cost categories. |
| Cost Allocation Tag | Monitor spending associated with activated project or environment tag values. |

| Setting | Selected value |
| --- | --- |
| Monitor name | `SY-AWS-Training-Cost-Monitor` |
| Monitor method | Managed by AWS |
| Monitor dimension | AWS Services |
| `Project` | `SY-AWS-Training` |
| `Purpose` | `CostManagement` |

The resource tags organize the monitor itself and do not narrow its selected cost dimension. The service monitor covers supported services, not necessarily every type of charge. See [monitor setup](https://docs.aws.amazon.com/cost-management/latest/userguide/getting-started-ad.html).

<table><tr><td align="center"><a href="images/screenshot-13.png"><img src="images/screenshot-13.png" alt="Configuring an AWS-managed cost monitor to analyze individual service spending patterns independently." width="900"></a></td></tr></table>

<p><sub><strong>Screenshot 13:</strong> Configuring an AWS-managed cost monitor to analyze individual service spending patterns independently.</sub></p>

<table><tr><td align="center"><a href="images/service-monitoring.svg"><img src="images/service-monitoring.svg" alt="Illustrative independent service-level patterns; the highlighted anomaly is an example, not an account finding." width="900"></a></td></tr></table>

<p><sub><strong>Infographic:</strong> Illustrative independent service-level patterns; the highlighted anomaly is an example, not an account finding.</sub></p>

### 3.4 Configuring the Alert Subscription

I selected **Next**, created a new alert subscription, and configured daily summaries to my email address. I replaced the suggested $400 threshold with $1 above expected spending because the monthly training budget is only $20. The low absolute amount is appropriate for this small-account monitoring exercise, although it may need adjustment if future workloads produce more routine fluctuations.

| Setting | Observed configuration |
| --- | --- |
| Subscription name | `SY-AWS-Training-Cost-Alerts` |
| Alert frequency | Daily summaries |
| Recipient | Email address (redacted) |
| Threshold | $1.00 |
| Threshold type | Amount above expected spend |
| Percentage threshold | None |
| `Project` | `SY-AWS-Training` |
| `Purpose` | `CostManagement` |

| Frequency | Delivery method / purpose |
| --- | --- |
| Individual alerts | Amazon SNS; individual qualifying anomaly notifications. |
| Daily summaries | Email summary of qualifying anomalies for the prior day. |
| Weekly summaries | Email summary on a weekly cadence. |

A monitor identifies anomalies; a subscription controls which detected anomalies qualify for notification. An absolute impact threshold evaluates the monetary increase over expected spending. Percentage thresholds instead evaluate relative increases; combining thresholds with AND or OR conditions can refine notification criteria. I selected only the absolute threshold, since a large percentage increase can represent a small dollar amount in a low-cost account. Detected anomalies below the alert threshold can still appear in the console. See [alert subscription behavior](https://docs.aws.amazon.com/aws-cost-management/latest/APIReference/API_AnomalySubscription.html).

<table><tr><td align="center"><a href="images/screenshot-14.png"><img src="images/screenshot-14.png" alt="Configuring daily email summaries and an absolute anomaly-impact threshold for financially significant spending increases." width="900"></a></td></tr></table>

<p><sub><strong>Screenshot 14:</strong> Configuring daily email summaries and an absolute anomaly-impact threshold for financially significant spending increases.</sub></p>

<table><tr><td align="center"><a href="images/anomaly-threshold.svg"><img src="images/anomaly-threshold.svg" alt="Illustrative $1.50 unexpected cost impact compared with the configured $1 notification threshold." width="900"></a></td></tr></table>

<p><sub><strong>Infographic:</strong> Illustrative $1.50 unexpected cost impact compared with the configured $1 notification threshold.</sub></p>

### 3.5 Verifying Monitor Creation and Reviewing the Console Warning

I created the monitor and opened its details. The green success message confirmed creation of `SY-AWS-Training-Cost-Monitor`. The details showed AWS Services, Managed by AWS, All services, and one associated subscription. The creation date displayed by AWS was 2026-12-06.

A separate red message mentioned a limitation for AWS-managed Cost Category, Cost Allocation Tag or Linked Account monitors. The selected monitor type was AWS Services. The exact cause of the message was not established; I did not assume an additional monitor was created or that the successful service monitor failed. The final home dashboard later confirmed one active monitor. AWS documents monitor limits in its [quotas and restrictions](https://docs.aws.amazon.com/cost-management/latest/userguide/management-limits.html).

| Monitor result | Observed value |
| --- | --- |
| Creation | Successful |
| Monitor type | AWS Services |
| Managed by | AWS |
| Detected anomalies (MTD) | 0 |
| Month-to-date expenditure | $1.31 |
| Total anomaly cost impact | No amount displayed |
| Alert subscriptions | 1 |

<table><tr><td align="center"><a href="images/screenshot-15.png"><img src="images/screenshot-15.png" alt="Verifying successful creation of the cost monitor and its associated subscription, alongside the initial anomaly status." width="900"></a></td></tr></table>

<p><sub><strong>Screenshot 15:</strong> Verifying successful creation of the cost monitor and its associated subscription, alongside the initial anomaly status.</sub></p>

<table><tr><td align="center"><a href="images/anomaly-monitor-summary.svg"><img src="images/anomaly-monitor-summary.svg" alt="Initial monitor verification with one attached subscription and zero reported anomalies." width="900"></a></td></tr></table>

<p><sub><strong>Infographic:</strong> Initial monitor verification with one attached subscription and zero reported anomalies.</sub></p>

### 3.6 Verifying the Subscription Association

I opened the subscription details and selected **Attached cost monitors**. The page confirmed the daily summary frequency, $1 threshold, tags and association with `SY-AWS-Training-Cost-Monitor`. The displayed threshold applies when the anomaly impact reaches or exceeds $1. The recipient was entered in the creation form; this particular verification screen showed the monitor association rather than the Subscribers tab.

The subscription and monitor were successfully configured. I did not generate artificial expenditure to trigger an anomaly or verify delivery of an email, and I did not claim that the monitor had already learned every new service's usage pattern.

<table><tr><td align="center"><a href="images/screenshot-16.png"><img src="images/screenshot-16.png" alt="Verifying the attachment of the alert subscription to the AWS-managed service monitor and its notification threshold." width="900"></a></td></tr></table>

<p><sub><strong>Screenshot 16:</strong> Verifying the attachment of the alert subscription to the AWS-managed service monitor and its notification threshold.</sub></p>

> [!IMPORTANT]
> **SAA-C03 EXAM CONNECTION** — A $1 anomaly threshold is not a $1 daily budget. It refers to the impact of a detected anomaly relative to expected spending. The $16 budget alert refers to accumulated actual monthly cost.

> [!TIP]
> **Knowledge check:** If a service normally costs $0.50 and an identified anomaly results in $2.00 of spending, what is its impact? **Answer:** $1.50. It exceeds the configured $1 impact threshold and qualifies for a notification according to the subscription cadence, if detected by AWS.

---

## 04 Reviewing Free Tier Utilization

### 4.1 Examining Eligible Service Usage

I opened **Billing and Cost Management → Free Tier** to review current and forecasted consumption of applicable allowances. The summary reported 12 offers in use and zero offers at or above their limits. Eight of the twelve offers were visible on the captured page.

| Visible offer | Actual usage % | Forecasted usage % |
| --- | ---: | ---: |
| AWS KMS requests | 1.12% | 5.79% |
| SageMaker Canvas session hours | 0.83% | 4.27% |
| CloudWatch data processing | 0.76% | 3.95% |
| Service Catalog API calls | 0.60% | 3.10% |
| CloudWatch metrics | 0.55% | 2.85% |
| CloudWatch alarms | 0.03% | 0.13% |
| CloudWatch requests | 0.01% | 0.04% |
| AWS Glue catalog requests | 0.01% | 0.03% |

The dashboard reports current consumption and estimated month-end utilization relative to the applicable offer. Some usage quantities are displayed rounded to whole units, so the percentages are more useful for small observed consumption. I did not modify any Free Tier settings.

<table><tr><td align="center"><a href="images/screenshot-17.png"><img src="images/screenshot-17.png" alt="Reviewing actual and forecasted Free Tier utilization to anticipate potential charges beyond applicable allowances." width="900"></a></td></tr></table>

<p><sub><strong>Screenshot 17:</strong> Reviewing actual and forecasted Free Tier utilization to anticipate potential charges beyond applicable allowances.</sub></p>

<table><tr><td align="center"><a href="images/free-tier-utilization.svg"><img src="images/free-tier-utilization.svg" alt="Observed utilization of eight visible Free Tier offers; all twelve tracked offers were below their limits." width="900"></a></td></tr></table>

<p><sub><strong>Infographic:</strong> Observed utilization of eight visible Free Tier offers; all twelve tracked offers were below their limits.</sub></p>

> [!WARNING]
> Free Tier utilization below 100% does not mean the entire AWS account is free of charges. Resources and usage outside the listed offers may be billable. Eligibility and terms vary by offer and account.

> [!TIP]
> **Knowledge check:** If a Free Tier offer forecasts 110% utilization, does AWS automatically stop the service at 100%? **Answer:** No. Free Tier tracking informs the user of allowance consumption; exceeding the allowance can result in charges.

---

## 05 Understanding Cost Allocation Tags

### 5.1 Reviewing Available Tag Keys

I opened **Billing and Cost Management → Cost Allocation Tags**. The dashboard listed 23 tag keys, with all visible entries on the captured page inactive. I reviewed existing keys without activating or deactivating any.

| Visible tag key | Purpose |
| --- | --- |
| `aws:cloudformation:logical-id` | Identifies CloudFormation resource logical IDs. |
| `aws:cloudformation:stack-id` | Associates resources with a CloudFormation stack. |
| `aws:cloudformation:stack-name` | Identifies a CloudFormation stack by name. |
| `aws:createdBy` | AWS-generated creation metadata for supported resources. |
| `aws:elasticfilesystem:default-backup` | Metadata associated with EFS default backup configuration. |
| `CleanupEligible` | Custom organizational tag used for cleanup eligibility. |

Resource tagging provides metadata; cost allocation tag activation makes supported costs available for grouping and filtering in cost reports. AWS-generated tags use the reserved `aws:` prefix; user-defined keys are created according to organizational needs. Tag keys may take up to 24 hours to appear for activation after being applied. See [activating user-defined tags](https://docs.aws.amazon.com/awsaccountbilling/latest/aboutv2/activating-tags.html).

<table><tr><td align="center"><a href="images/screenshot-18.png"><img src="images/screenshot-18.png" alt="Reviewing cost allocation tag keys and activation status to understand project-level expenditure tracking." width="900"></a></td></tr></table>

<p><sub><strong>Screenshot 18:</strong> Reviewing cost allocation tag keys and activation status to understand project-level expenditure tracking.</sub></p>

### 5.2 Planning Project-Level Cost Visibility

For future implementations, a consistent tagging scheme would allow expenditure to be attributed to separate projects. The following are proposed conventions, not deployed capstone resources or activated cost allocation tags.

| Tag key | Example value |
| --- | --- |
| `Project` | `Personal-Capstone` |
| `Environment` | `Development` |
| `Application` | `WebApplication` |
| `Owner` | `SY` |
| `Purpose` | `CloudEngineering` |
| `CleanupEligible` | `True` |

Apply the selected keys consistently to supported workload resources, activate the relevant cost allocation keys from Billing, then group or filter cost reports by the activated key. Tags applied to the budget, monitor and subscription in this activity were resource metadata only; they did not create a project-specific cost filter.

<table><tr><td align="center"><a href="images/project-cost-allocation.svg"><img src="images/project-cost-allocation.svg" alt="Proposed tagging, activation and cost analysis workflow for future projects." width="900"></a></td></tr></table>

<p><sub><strong>Infographic:</strong> Proposed tagging, activation and cost analysis workflow for future projects.</sub></p>

> [!TIP]
> **Knowledge check:** Does assigning `Project=Personal-Capstone` immediately make that project a selectable cost reporting group? **Answer:** Not necessarily. The relevant cost allocation tag key must be activated and billing data must become available.

---

## 06 Final Financial Monitoring Verification

### 6.1 Reviewing the Consolidated Dashboard

I returned to **Billing and Cost Management → Home** and verified the updated Cost monitor panel. The dashboard now showed two active budgets with status OK, and one active anomaly monitor with no detected anomalies. This confirmed the new monitoring configuration at account level while preserving the previously existing budget.

| Metric | Before | After |
| --- | --- | --- |
| Active budgets | 1 | 2 |
| Budget status | OK | OK |
| Cost anomaly monitoring | Setup required | 1 active monitor |
| Detected anomalies | No monitor configured | None detected |
| Month-to-date expenditure | $1.31 | $1.31 |
| Forecasted expenditure | $2.83 | $2.83 |

The anomaly-monitor setup recommendation was no longer displayed. Alternate billing contact and Cost Optimization Hub recommendations remained. I did not enable Cost Optimization Hub or modify the alternate billing contact.

<table><tr><td align="center"><a href="images/screenshot-19.png"><img src="images/screenshot-19.png" alt="Verifying the consolidated financial monitoring dashboard after creating the recurring budget and automated cost anomaly monitor." width="900"></a></td></tr></table>

<p><sub><strong>Screenshot 19:</strong> Verifying the consolidated financial monitoring dashboard after creating the recurring budget and automated cost anomaly monitor.</sub></p>

<table><tr><td align="center"><a href="images/financial-control-dashboard.svg"><img src="images/financial-control-dashboard.svg" alt="Final verified Billing Home metrics and active monitoring counts." width="900"></a></td></tr></table>

<p><sub><strong>Infographic:</strong> Final verified Billing Home metrics and active monitoring counts.</sub></p>

### 6.2 Retained Configuration

| Resource | Verified state | Settings |
| --- | --- | --- |
| `SY-AWS-Training-Monthly-Budget` | Created; healthy | $20 monthly recurring; actual cost > 80%; email |
| `SY-AWS-Training-Cost-Monitor` | Created; active | AWS-managed; AWS Services |
| `SY-AWS-Training-Cost-Alerts` | Created; attached | Daily summaries; impact ≥ $1; email |
| Pre-existing budget | Retained | Not modified or inspected in detail |
| Budget actions | Not configured | No automatic intervention |
| Notification delivery | Not tested | No artificial spend generated |

> [!NOTE]
> **KEY TAKEAWAY** — The two configured financial controls serve distinct purposes: a fixed monthly spending target and unexpected service-level spending detection. Their successful creation and association were verified in the console, not by inducing charges.

---

## 07 Operational Practices, Cost Considerations and Retention

### 7.1 Monitoring Limitations and Investigation Approach

I reviewed Cost Explorer briefly but did not complete its historical cost investigation. The initial monthly report for June–November 2026 returned approximately $0.00 across 22 services. The Billing Home values were different. Credits, refunds, date range and differences in calculation or update timing are possible explanations, but none was confirmed. I did not save or publish an unverified cost analysis. AWS explains the differences between [Billing and Cost Explorer data](https://docs.aws.amazon.com/awsaccountbilling/latest/aboutv2/differences-billing-data-cost-explorer-data.html).

When an alert arrives, an appropriate operational response is to check the affected period, service, Region and usage type; identify the associated resources; compare expected and observed utilization; and take targeted corrective action. This is a recommended workflow, not an anomaly investigation I performed in this activity.

| Control | Limitation | Operational response |
| --- | --- | --- |
| Actual-cost budget alert | Billing updates can be delayed. | Review the budget and underlying usage regularly. |
| Anomaly detection | Requires historical data and has processing delay. | Investigate qualifying anomalies; do not assume zero anomalies means zero risk. |
| Daily summary | Notifications are consolidated rather than immediate. | Select SNS-based individual notifications if operational needs justify them. |
| Free Tier | Applies only to eligible offers. | Check service-specific allowances and account terms. |
| Cost allocation tags | Requires activation and supported tagged usage. | Standardize tagging and review coverage. |

### 7.2 Cost and Resource Retention

I retained the new cost budget, anomaly monitor and subscription as ongoing safeguards for future AWS projects. This activity did not deploy new compute, database or networking infrastructure. Standard budget monitoring and Cost Anomaly Detection are offered without separate service charges for these notification-only configurations; paid budget reports, certain actions and SNS usage can have separate costs. See [AWS Budgets pricing](https://aws.amazon.com/aws-cost-management/aws-budgets/pricing/) and [AWS Cost Anomaly Detection](https://aws.amazon.com/aws-cost-management/aws-cost-anomaly-detection/).

If these controls are no longer required, review and remove the specific subscription and monitor through Cost Anomaly Detection, and delete only the dedicated training budget through Budgets. Deleting monitoring does not delete underlying AWS resources or remove incurred charges. Existing unrelated budgets and resources should be preserved. No cleanup was performed on the monitoring controls because retention was the objective.

### 7.3 Production Considerations

| Area | Recommended improvement for future projects |
| --- | --- |
| Budget design | Add earlier actual thresholds and forecast alerts where justified; use project-specific budget scope. |
| Notifications | Verify recipient eligibility and delivery through an appropriate non-disruptive process. |
| Anomaly response | Define owners, triage procedures and escalation paths. |
| Permissions | Restrict budget and monitoring administration with least privilege. |
| Automated actions | Evaluate carefully scoped actions, permissions, approval and service disruption risks before activation. |
| Cost allocation | Activate standardized project keys and track tag coverage. |
| Governance | Revisit spending assumptions, thresholds and service usage as the architecture changes. |

---

## 08 SAA-C03 Review and Technical Competencies

### 8.1 Exam Review

| Scenario | Appropriate service or concept | Reason |
| --- | --- | --- |
| Notify the administrator as spending exceeds a fixed target | AWS Budgets | Compares recorded or forecasted expenditure with user-defined targets. |
| Detect an unexpected increase relative to usual service expenditure | Cost Anomaly Detection | Uses learned spending patterns. |
| Identify the most expensive services in the last six months | Cost Explorer | Groups and filters historical costs. |
| Attribute spend to applications or projects | Activated cost allocation tags | Provides a cost reporting dimension for supported tagged usage. |
| Determine eligible free usage consumed | Free Tier dashboard | Tracks applicable usage limits and forecasts. |
| Apply a supported response to a threshold | Budget actions | Can execute specific configured actions with proper permissions. |

### 8.2 Knowledge Check

| Question | Answer and reasoning |
| --- | --- |
| What amount triggers the configured 80% budget alert? | $16, because $20 × 0.80 = $16; the observed alert condition is actual cost greater than 80%. |
| Does the $1 anomaly threshold restrict total AWS spend to $1? | No. It controls notifications for detected anomaly impact above expected expenditure. |
| Why select AWS-managed service monitoring? | Individual service analysis avoids manually maintaining a list of supported services. |
| Does a legacy active budget email require a new verification? | The observed console shows Active (legacy), which AWS documents as eligible without new verification. |
| Can zero detected anomalies prove there are no unexpected costs? | No. Detection depends on processed data, historical patterns and supported coverage. |
| Why is a resource tag not automatically a reporting filter? | Cost allocation activation and processing are separate from tagging the resource. |

### 8.3 Technical Competencies and Skills Matrix

| Competency | Demonstrated activity | Evidence |
| --- | --- | --- |
| Financial visibility | Established cost baseline and compared final dashboard | Screenshots 01, 19 |
| Budget administration | Configured advanced recurring cost budget | Screenshots 02–05, 08–10 |
| Threshold design | Configured 80% actual-cost alert | Screenshots 06–08, 10 |
| Notification governance | Reviewed actions and email eligibility | Screenshots 07, 10 |
| Anomaly monitoring | Created AWS-managed service monitor | Screenshots 11–13, 15 |
| Subscription integration | Configured daily summaries and verified attached monitor | Screenshots 14–16 |
| Usage allowance review | Analyzed Free Tier metrics | Screenshot 17 |
| Cost allocation literacy | Reviewed tag keys and activation status | Screenshot 18 |
| Financial governance | Verified persistent monitoring without automatic shutdown | Screenshot 19 |

### 8.4 Final Technical Reflection

This activity established practical financial monitoring that can remain active as the AWS environment evolves. I learned how a recurring budget, actual-cost alerts and independent service-level anomaly monitoring address different cost-management needs. I also distinguished resource tags from activated cost allocation keys and verified the account's Free Tier utilization without assuming that the entire account was cost-free.

The key architectural lesson is that cost optimization requires both visibility and operational response. Monitoring helps identify financial risk, but the engineer must still investigate usage, manage resources responsibly and select controls appropriate to the workload.

### Official AWS References

- [AWS Billing Home](https://docs.aws.amazon.com/awsaccountbilling/latest/aboutv2/view-billing-dashboard.html)
- [Managing costs with AWS Budgets](https://docs.aws.amazon.com/cost-management/latest/userguide/budgets-managing-costs.html)
- [Creating a cost budget](https://docs.aws.amazon.com/cost-management/latest/userguide/create-cost-budget.html)
- [Budget email recipients](https://docs.aws.amazon.com/cost-management/latest/userguide/budgets-email-recipients.html)
- [Cost Anomaly Detection](https://docs.aws.amazon.com/cost-management/latest/userguide/manage-ad.html)
- [Setting up monitors and subscriptions](https://docs.aws.amazon.com/cost-management/latest/userguide/getting-started-ad.html)
- [Cost allocation tag activation](https://docs.aws.amazon.com/awsaccountbilling/latest/aboutv2/activating-tags.html)

