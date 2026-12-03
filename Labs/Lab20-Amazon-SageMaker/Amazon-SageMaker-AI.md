![Amazon SageMaker AI banner](../../assets/sagemaker-banner.svg)

# Amazon SageMaker AI — Machine Learning & Time-Series Forecasting
**SAGEMAKER CANVAS / AUTOML / AMAZON S3 / IAM / TIME-SERIES FORECASTING / AWS CLI**

Amazon SageMaker AI provides managed infrastructure and tools for building, training, evaluating and operating machine learning models. SageMaker Canvas provides a visual, no-code environment for these tasks, allowing users to develop predictive models without provisioning training servers or implementing algorithms themselves.

I configured a SageMaker domain and a dedicated user profile, prepared ten years of historical Apple (AAPL) market data, stored the dataset in Amazon S3 and imported it into Canvas. I then trained a time-series model, evaluated its performance and generated a 30-day probabilistic forecast. This implementation combined the [IAM principles](../Lab01-AWS-CLI/AWS-CLI-LAB.md) I had previously applied with managed machine learning infrastructure and S3 object storage.

I also verified the resource lifecycle, including the inference endpoint automatically provisioned by Canvas and the residual endpoint configuration that I removed through AWS CLI. The forecast was an engineering demonstration, not an investment strategy.

---

## Contents
- [01 Purpose and Core Concepts](#01-purpose-and-core-concepts)
- [02 Configuring SageMaker AI and IAM](#02-configuring-sagemaker-ai-and-iam)
- [03 Preparing and Importing the Dataset](#03-preparing-and-importing-the-dataset)
- [04 Building the Time-Series Model](#04-building-the-time-series-model)
- [05 Evaluating Model Performance](#05-evaluating-model-performance)
- [06 Generating and Exporting Forecasts](#06-generating-and-exporting-forecasts)
- [07 Resource Cleanup and Verification](#07-resource-cleanup-and-verification)
- [08 Cost Analysis and Production Considerations](#08-cost-analysis-and-production-considerations)
- [09 Technical Competencies and Exam Review](#09-technical-competencies-and-exam-review)
- [References](#references)

## Architecture Highlight

The architecture combines historical market observations, durable S3 object storage, IAM-authorized access and managed training and inference. The temporary SageMaker resources were subsequently removed.

![Architecture of the implemented SageMaker Canvas forecasting workflow.](images/sagemaker-architecture.svg)

*Architecture of the implemented SageMaker Canvas forecasting workflow.*

```mermaid
flowchart LR
    CSV[Historical AAPL CSV] --> S3[Amazon S3 dataset]
    subgraph SM[Amazon SageMaker AI - us-east-1]
      D[Domain] --> U[User profile]
      U --> C[Canvas application]
      C --> M[Quick build model]
      M --> E[Canvas-managed inference endpoint]
    end
    S3 --> C
    R[IAM execution role] -.-> C
    R -.-> S3
    E --> F[30-day P10 P50 P90 forecast]
    F --> X[Local CSV export]
```

---

## 01 Purpose and Core Concepts

### 1.1 Purpose and objectives

I used a managed ML environment to demonstrate the complete lifecycle of a predictive workload, from data preparation to resource teardown. The main engineering objectives were to configure an execution environment, establish authorized data access, select an appropriate model type, interpret quantitative evaluation metrics, and understand the compute resources that remain after a model is used.

| Service or concept | Function in this implementation |
| --- | --- |
| SageMaker AI | Managed machine learning platform |
| SageMaker Canvas | Visual model development and inference workflow |
| Domain | Administrative boundary for user profiles, applications and storage settings |
| User profile | User-specific application configuration inside the domain |
| IAM execution role | Service permissions for accessing authorized AWS resources |
| Amazon S3 | Source dataset and service-generated artifacts |
| AutoML | Automated candidate training and model evaluation |
| Time-series forecasting | Predicts future values from time-ordered observations |
| Inference endpoint | Managed compute serving model predictions |

### 1.2 Real-world applications

Forecasting supports inventory replenishment, energy demand planning, staffing and capacity management. In each case the time series identifier distinguishes entities such as a product, meter or location, timestamps identify the observation period, and a numeric target represents the quantity to predict. A financial series is a useful example of data with irregular market calendars, but it is especially sensitive to nonstationarity and uncertainty.

> [!IMPORTANT]
> **SAA-C03 Exam Connection:** Choose SageMaker AI for custom ML development and managed model training. Canvas is a no-code interface, not a separate database or a replacement for IAM. Pretrained AI services such as Amazon Rekognition and Amazon Textract are preferable when the task matches their specialized APIs and custom training is unnecessary.

> [!TIP]
> **Knowledge check:** Which service stores the historical dataset independently of the training compute? **Answer:** Amazon S3. **Reason:** S3 provides durable object storage that can be accessed by authorized training and prediction workloads without coupling data persistence to a running instance.

---

## 02 Configuring SageMaker AI and IAM

### 2.1 Creating the domain

I opened Amazon SageMaker AI in N. Virginia (`us-east-1`) and selected the single-user Quick setup option. This workflow provisions an environment and execution role with AWS-managed policies, reducing setup effort. The organizational setup provides additional controls over networking, permissions and encryption and is a better starting point when strict enterprise boundaries are required.

<table><tr><td align="center"><a href="images/screenshot-01.png"><img src="images/screenshot-01.png" alt="Screenshot 01: Initial SageMaker AI dashboard." width="1100"></a></td></tr></table>

<p><sub><strong>Screenshot 01:</strong> Initial SageMaker AI dashboard.</sub></p>

<table><tr><td align="center"><a href="images/screenshot-02.png"><img src="images/screenshot-02.png" alt="Screenshot 02: Single-user Quick setup selected." width="1100"></a></td></tr></table>

<p><sub><strong>Screenshot 02:</strong> Single-user Quick setup selected.</sub></p>

<table><tr><td align="center"><a href="images/screenshot-03.png"><img src="images/screenshot-03.png" alt="Screenshot 03: Studio setup completed." width="526"></a></td></tr></table>

<p><sub><strong>Screenshot 03:</strong> Studio setup completed.</sub></p>

<table><tr><td align="center"><a href="images/screenshot-04.png"><img src="images/screenshot-04.png" alt="Screenshot 04: Domain in service." width="1100"></a></td></tr></table>

<p><sub><strong>Screenshot 04:</strong> Domain in service.</sub></p>

### 2.2 Reviewing domain configuration

I inspected the domain settings, networking, storage and resource configuration. The domain used IAM authentication and public internet access through the SageMaker-managed network mode. The displayed VPC and six subnets were associated with the domain; I did not create a separate VPC for this implementation.

| Setting | Observed configuration |
| --- | --- |
| Domain | `QuickSetupDomain-20261202T221783` |
| Domain ID | `d-d2qyxbezum9m` |
| Region | `us-east-1` |
| VPC | `vpc-05ef14bffcafd1937` |
| Authentication | IAM |
| Network mode | Public internet access |
| Security groups selected | None displayed |
| HomeEfsCreation | Disabled |
| Private / shared default EBS size | 5 GB each |
| Private / shared maximum EBS size | 100 GB each |
| Secondary storage | Enabled; S3 `studio/` prefix |
| Custom tag propagation | Disabled |

The secondary storage bucket used the account-derived name `sagemaker-us-east-1-<ACCOUNT-ID>`. The account suffix is redacted here and in the images; the placeholder is descriptive, not a literal S3 bucket name. No EFS home file system was created by the domain. The EBS values are configuration limits, not evidence that volumes of those sizes were allocated.

<table><tr><td align="center"><a href="images/screenshot-05.png"><img src="images/screenshot-05.png" alt="Screenshot 05: Domain settings and IAM authentication." width="1100"></a></td></tr></table>

<p><sub><strong>Screenshot 05:</strong> Domain settings and IAM authentication.</sub></p>

<table><tr><td align="center"><a href="images/screenshot-06.png"><img src="images/screenshot-06.png" alt="Screenshot 06: Network and storage configuration." width="1100"></a></td></tr></table>

<p><sub><strong>Screenshot 06:</strong> Network and storage configuration.</sub></p>

<table><tr><td align="center"><a href="images/screenshot-07.png"><img src="images/screenshot-07.png" alt="Screenshot 07: Secondary storage and tag settings with account suffix redacted." width="1100"></a></td></tr></table>

<p><sub><strong>Screenshot 07:</strong> Secondary storage and tag settings with account suffix redacted.</sub></p>

I added consistent resource tags to identify the environment and its purpose. These can support inventory and cost attribution when the relevant cost allocation tags are activated in AWS Billing.

| Key | Value |
| --- | --- |
| Project | SY-AWS-Training |
| Environment | Training |
| Purpose | MachineLearning |
| ManagedBy | Manual |

<table><tr><td align="center"><a href="images/screenshot-08.png"><img src="images/screenshot-08.png" alt="Screenshot 08: Domain resource tags." width="884"></a></td></tr></table>

<p><sub><strong>Screenshot 08:</strong> Domain resource tags.</sub></p>

### 2.3 Creating a dedicated user profile

I retained the automatically created default user profile and created `SY-SageMaker-User` within the same domain. A profile is not an IAM user; it represents a SageMaker application identity and configuration boundary. I reused the domain execution role rather than creating a redundant role.

| Setting | Value |
| --- | --- |
| Name | `SY-SageMaker-User` |
| Execution role | `AmazonSageMaker-ExecutionRole-20261202T221783` |
| Studio application | Updated |
| JupyterLab / Code Editor | Enabled |
| RStudio | Disabled |
| Canvas artifact storage | System managed |
| Custom encryption key | None selected |
| Amazon Q Developer in Canvas | Disabled in final profile |
| Direct model deployment permission | Enabled |
| Model Registry registration permission | Enabled |
| Local file upload | Enabled |
| Custom POSIX configuration | Not configured |
| Home EFS | Inherits domain settings; domain EFS creation disabled |

I reviewed application configuration and UI visibility. Displaying an application in Studio does not launch it or grant unrestricted access; IAM policies and application-level settings govern actual use. Enabling local file uploads configures CORS for supported browser operations, not public access to bucket objects.

<table><tr><td align="center"><a href="images/screenshot-09.png"><img src="images/screenshot-09.png" alt="Screenshot 09: Automatically generated default user profile." width="1100"></a></td></tr></table>

<p><sub><strong>Screenshot 09:</strong> Automatically generated default user profile.</sub></p>

<table><tr><td align="center"><a href="images/screenshot-10.png"><img src="images/screenshot-10.png" alt="Screenshot 10: New user profile name and execution role." width="978"></a></td></tr></table>

<p><sub><strong>Screenshot 10:</strong> New user profile name and execution role.</sub></p>

<table><tr><td align="center"><a href="images/screenshot-11.png"><img src="images/screenshot-11.png" alt="Screenshot 11: Application configuration options." width="1002"></a></td></tr></table>

<p><sub><strong>Screenshot 11:</strong> Application configuration options.</sub></p>

<table><tr><td align="center"><a href="images/screenshot-12.png"><img src="images/screenshot-12.png" alt="Screenshot 12: Canvas storage and optional integrations." width="692"></a></td></tr></table>

<p><sub><strong>Screenshot 12:</strong> Canvas storage and optional integrations.</sub></p>

<table><tr><td align="center"><a href="images/screenshot-13.png"><img src="images/screenshot-13.png" alt="Screenshot 13: Model operations and local upload CORS configuration." width="708"></a></td></tr></table>

<p><sub><strong>Screenshot 13:</strong> Model operations and local upload CORS configuration.</sub></p>

<table><tr><td align="center"><a href="images/screenshot-14.png"><img src="images/screenshot-14.png" alt="Screenshot 14: Ready-to-use model role and Code Editor options." width="709"></a></td></tr></table>

<p><sub><strong>Screenshot 14:</strong> Ready-to-use model role and Code Editor options.</sub></p>

<table><tr><td align="center"><a href="images/screenshot-15.png"><img src="images/screenshot-15.png" alt="Screenshot 15: Machine learning tool visibility settings." width="705"></a></td></tr></table>

<p><sub><strong>Screenshot 15:</strong> Machine learning tool visibility settings.</sub></p>

<table><tr><td align="center"><a href="images/screenshot-16.png"><img src="images/screenshot-16.png" alt="Screenshot 16: Studio application visibility settings." width="922"></a></td></tr></table>

<p><sub><strong>Screenshot 16:</strong> Studio application visibility settings.</sub></p>

<table><tr><td align="center"><a href="images/screenshot-17.png"><img src="images/screenshot-17.png" alt="Screenshot 17: Data and storage settings." width="941"></a></td></tr></table>

<p><sub><strong>Screenshot 17:</strong> Data and storage settings.</sub></p>

<table><tr><td align="center"><a href="images/screenshot-18.png"><img src="images/screenshot-18.png" alt="Screenshot 18: Review of profile and Canvas configuration." width="987"></a></td></tr></table>

<p><sub><strong>Screenshot 18:</strong> Review of profile and Canvas configuration.</sub></p>

<table><tr><td align="center"><a href="images/screenshot-19.png"><img src="images/screenshot-19.png" alt="Screenshot 19: Review of application visibility." width="702"></a></td></tr></table>

<p><sub><strong>Screenshot 19:</strong> Review of application visibility.</sub></p>

<table><tr><td align="center"><a href="images/screenshot-20.png"><img src="images/screenshot-20.png" alt="Screenshot 20: Review of remaining tools and inherited storage." width="711"></a></td></tr></table>

<p><sub><strong>Screenshot 20:</strong> Review of remaining tools and inherited storage.</sub></p>

<table><tr><td align="center"><a href="images/screenshot-21.png"><img src="images/screenshot-21.png" alt="Screenshot 21: Both user profiles listed." width="1100"></a></td></tr></table>

<p><sub><strong>Screenshot 21:</strong> Both user profiles listed.</sub></p>

<table><tr><td align="center"><a href="images/screenshot-22.png"><img src="images/screenshot-22.png" alt="Screenshot 22: Custom user profile in service." width="1100"></a></td></tr></table>

<p><sub><strong>Screenshot 22:</strong> Custom user profile in service.</sub></p>

<table><tr><td align="center"><a href="images/screenshot-23.png"><img src="images/screenshot-23.png" alt="Screenshot 23: Effective secondary storage and lifecycle settings." width="1100"></a></td></tr></table>

<p><sub><strong>Screenshot 23:</strong> Effective secondary storage and lifecycle settings.</sub></p>

<table><tr><td align="center"><a href="images/screenshot-24.png"><img src="images/screenshot-24.png" alt="Screenshot 24: Final Canvas settings, including disabled Amazon Q Developer." width="1100"></a></td></tr></table>

<p><sub><strong>Screenshot 24:</strong> Final Canvas settings, including disabled Amazon Q Developer.</sub></p>

### 2.4 Reviewing the execution role and trust relationship

I opened IAM and inspected the automatically provisioned roles. The primary execution role contained 13 AWS-managed policies, including `AmazonSageMakerFullAccess`, Canvas-related policies and managed AI capabilities. The broad permission set was created by the setup workflow; I did not author these policies individually.

The trust relationship permits SageMaker service principals to assume the role and tag sessions, subject to source restrictions. The visible policy statement included `sagemaker.amazonaws.com` and `job.sagemaker.amazonaws.com`, actions `sts:AssumeRole` and `sts:TagSession`, and conditions for `aws:SourceAccount` and `aws:SourceArn`. These conditions reduce confused-deputy risk by constraining the source of service requests. I inspected the existing policy rather than changing it.

A trust policy determines **who can assume a role**, while its permissions policies determine **what the assumed role can do**. The following diagram shows these distinct boundaries.

![IAM authentication and service execution-role boundaries.](images/sagemaker-identity.svg)

*IAM authentication and service execution-role boundaries.*

<table><tr><td align="center"><a href="images/screenshot-25.png"><img src="images/screenshot-25.png" alt="Screenshot 25: SageMaker-related IAM role inventory." width="1100"></a></td></tr></table>

<p><sub><strong>Screenshot 25:</strong> SageMaker-related IAM role inventory.</sub></p>

<table><tr><td align="center"><a href="images/screenshot-26.png"><img src="images/screenshot-26.png" alt="Screenshot 26: Execution role and attached AWS-managed policies." width="1100"></a></td></tr></table>

<p><sub><strong>Screenshot 26:</strong> Execution role and attached AWS-managed policies.</sub></p>

<table><tr><td align="center"><a href="images/screenshot-27.png"><img src="images/screenshot-27.png" alt="Screenshot 27: Trust relationship and source restrictions." width="1100"></a></td></tr></table>

<p><sub><strong>Screenshot 27:</strong> Trust relationship and source restrictions.</sub></p>

> [!IMPORTANT]
> **SAA-C03 Exam Connection:** Use IAM roles and temporary AWS STS credentials for AWS workloads instead of embedding long-lived access keys. A production execution role should restrict S3 access to the required bucket and prefixes, restrict KMS permissions if a customer-managed key is used, and avoid unnecessary service access.

> [!TIP]
> **Knowledge check:** Does a SageMaker user profile automatically replace IAM authorization? **Answer:** No. **Reason:** The profile defines application identity and settings; the IAM execution role controls service-level authorization, while the calling identity controls access to management operations.

---

## 03 Preparing and Importing the Dataset

### 3.1 Acquiring and preparing historical market data

I downloaded historical AAPL market data from [Nasdaq Historical Quotes](https://www.nasdaq.com/market-activity/stocks/aapl/historical) and prepared the dataset in Excel. I used a ten-year window ending December 2, 2026. I standardized date values to `YYYY-MM-DD`, removed currency formatting from numeric values, renamed the price fields and added a `Ticker` column populated with `AAPL`.

I saved the prepared dataset as `AAPL_20261202.csv`. The raw historical market data and exported prediction CSV are not distributed as repository attachments.

| Column | Type | Meaning |
| --- | --- | --- |
| Date | Datetime | Trading-day observation timestamp |
| MarketClose | Numeric | Closing price, USD |
| Volume | Numeric | Reported trading volume |
| MarketOpen | Numeric | Opening price, USD |
| High | Numeric | Intraday high, USD |
| Low | Numeric | Intraday low, USD |
| Ticker | Text | AAPL series identifier |

The source contained one record per observed trading date rather than one record per calendar day. Weekends and exchange holidays are absent, a distinction that becomes important during forecasting.

<table><tr><td align="center"><a href="images/screenshot-28.png"><img src="images/screenshot-28.png" alt="Screenshot 28: Nasdaq AAPL historical quotes and download option." width="1100"></a></td></tr></table>

<p><sub><strong>Screenshot 28:</strong> Nasdaq AAPL historical quotes and download option.</sub></p>

<table><tr><td align="center"><a href="images/screenshot-29.png"><img src="images/screenshot-29.png" alt="Screenshot 29: Initial downloaded historical market data." width="418"></a></td></tr></table>

<p><sub><strong>Screenshot 29:</strong> Initial downloaded historical market data.</sub></p>

<table><tr><td align="center"><a href="images/screenshot-30.png"><img src="images/screenshot-30.png" alt="Screenshot 30: Expanded historical dataset with Excel record count." width="491"></a></td></tr></table>

<p><sub><strong>Screenshot 30:</strong> Expanded historical dataset with Excel record count.</sub></p>

<table><tr><td align="center"><a href="images/screenshot-31.png"><img src="images/screenshot-31.png" alt="Screenshot 31: Prepared dataset with standardized column names and ticker." width="600"></a></td></tr></table>

<p><sub><strong>Screenshot 31:</strong> Prepared dataset with standardized column names and ticker.</sub></p>

### 3.2 Storing the dataset in Amazon S3

I opened the system-managed SageMaker bucket and created a `datasets/` prefix, retaining the default folder settings. I uploaded the prepared CSV into that prefix. An S3 folder is a key prefix, not a traditional hierarchical filesystem directory. Organizing inputs under a dedicated prefix makes lifecycle rules and access policies easier to scope.

| Setting | Value |
| --- | --- |
| Bucket | `sagemaker-us-east-1-<ACCOUNT-ID>` |
| Region | `us-east-1` |
| Object key | `datasets/AAPL_20261202.csv` |
| File type | text/csv |
| Upload size | 129.8 KB (S3 display) |
| Upload outcome | One successful file, zero failures |

I used the SageMaker bucket rather than changing the existing buckets from my [Amazon S3 implementation](../Lab17-Amazon-S3/Amazon-S3-Object-Storage.md).

<table><tr><td align="center"><a href="images/screenshot-32.png"><img src="images/screenshot-32.png" alt="Screenshot 32: SageMaker bucket alongside existing S3 buckets." width="1100"></a></td></tr></table>

<p><sub><strong>Screenshot 32:</strong> SageMaker bucket alongside existing S3 buckets.</sub></p>

<table><tr><td align="center"><a href="images/screenshot-33.png"><img src="images/screenshot-33.png" alt="Screenshot 33: Initially empty SageMaker bucket." width="1100"></a></td></tr></table>

<p><sub><strong>Screenshot 33:</strong> Initially empty SageMaker bucket.</sub></p>

<table><tr><td align="center"><a href="images/screenshot-34.png"><img src="images/screenshot-34.png" alt="Screenshot 34: Creation of datasets prefix." width="1100"></a></td></tr></table>

<p><sub><strong>Screenshot 34:</strong> Creation of datasets prefix.</sub></p>

<table><tr><td align="center"><a href="images/screenshot-35.png"><img src="images/screenshot-35.png" alt="Screenshot 35: Datasets prefix created." width="1100"></a></td></tr></table>

<p><sub><strong>Screenshot 35:</strong> Datasets prefix created.</sub></p>

<table><tr><td align="center"><a href="images/screenshot-36.png"><img src="images/screenshot-36.png" alt="Screenshot 36: CSV selected for S3 upload." width="1100"></a></td></tr></table>

<p><sub><strong>Screenshot 36:</strong> CSV selected for S3 upload.</sub></p>

<table><tr><td align="center"><a href="images/screenshot-37.png"><img src="images/screenshot-37.png" alt="Screenshot 37: Successful S3 upload." width="1100"></a></td></tr></table>

<p><sub><strong>Screenshot 37:</strong> Successful S3 upload.</sub></p>

### 3.3 Launching Canvas and importing from S3

I launched Canvas using the dedicated user profile. SageMaker provisioned the application workspace and presented the visual environment. I opened Datasets, created `SY-AAPL-Historical-Data` and selected Amazon S3 as the source. The execution role supplied the necessary service permissions; no public bucket access was required.

The import preview recognized the seven headers and displayed timestamps numerically. Canvas subsequently identified the `Date` column as Datetime, so a further conversion was unnecessary.

![Dataset ingestion from S3 into SageMaker Canvas.](images/sagemaker-s3-import.svg)

*Dataset ingestion from S3 into SageMaker Canvas.*

<table><tr><td align="center"><a href="images/screenshot-38.png"><img src="images/screenshot-38.png" alt="Screenshot 38: Custom profile selected for Canvas launch." width="1100"></a></td></tr></table>

<p><sub><strong>Screenshot 38:</strong> Custom profile selected for Canvas launch.</sub></p>

<table><tr><td align="center"><a href="images/screenshot-39.png"><img src="images/screenshot-39.png" alt="Screenshot 39: Canvas launch action." width="1100"></a></td></tr></table>

<p><sub><strong>Screenshot 39:</strong> Canvas launch action.</sub></p>

<table><tr><td align="center"><a href="images/screenshot-40.png"><img src="images/screenshot-40.png" alt="Screenshot 40: Canvas application provisioning." width="961"></a></td></tr></table>

<p><sub><strong>Screenshot 40:</strong> Canvas application provisioning.</sub></p>

<table><tr><td align="center"><a href="images/screenshot-41.png"><img src="images/screenshot-41.png" alt="Screenshot 41: Canvas workspace home." width="1100"></a></td></tr></table>

<p><sub><strong>Screenshot 41:</strong> Canvas workspace home.</sub></p>

<table><tr><td align="center"><a href="images/screenshot-42.png"><img src="images/screenshot-42.png" alt="Screenshot 42: Dataset inventory before import." width="1100"></a></td></tr></table>

<p><sub><strong>Screenshot 42:</strong> Dataset inventory before import.</sub></p>

<table><tr><td align="center"><a href="images/screenshot-43.png"><img src="images/screenshot-43.png" alt="Screenshot 43: Custom tabular dataset name." width="638"></a></td></tr></table>

<p><sub><strong>Screenshot 43:</strong> Custom tabular dataset name.</sub></p>

<table><tr><td align="center"><a href="images/screenshot-44.png"><img src="images/screenshot-44.png" alt="Screenshot 44: Amazon S3 data source and CSV selection." width="1100"></a></td></tr></table>

<p><sub><strong>Screenshot 44:</strong> Amazon S3 data source and CSV selection.</sub></p>

<table><tr><td align="center"><a href="images/screenshot-45.png"><img src="images/screenshot-45.png" alt="Screenshot 45: S3 import preview." width="1100"></a></td></tr></table>

<p><sub><strong>Screenshot 45:</strong> S3 import preview.</sub></p>

<table><tr><td align="center"><a href="images/screenshot-46.png"><img src="images/screenshot-46.png" alt="Screenshot 46: Imported dataset in Ready status." width="1100"></a></td></tr></table>

<p><sub><strong>Screenshot 46:</strong> Imported dataset in Ready status.</sub></p>

The dataset inventory confirmed version V1, one source file, 2,513 rows, seven columns and 17,591 cells. The Excel count of 2,514 included the header. The two displays of file size (129.8 KB and 132 kB) reflect the console's different units and rounding, not evidence of a different file.

> [!TIP]
> **Knowledge check:** Why does Canvas need the execution role when the CSV already exists in S3? **Answer:** The service needs authorization to read the object. **Reason:** Storing data in S3 does not grant other AWS services access automatically.

> [!NOTE]
> **Key takeaway:** Dataset ingestion was independently verified by the Ready status, matching schema and expected row count.

---

## 04 Building the Time-Series Model

### 4.1 Creating the model and checking data quality

I created `SY-AAPL-Forecasting` using the Predictive analysis problem category and selected the imported dataset. Canvas showed no missing or mismatched values across existing observations, including 2,513 unique dates and one ticker value. This verifies the structure of recorded rows; it does not prove that all calendar dates are present.

| Attribute | Detected type | Missing | Mismatched | Unique |
| --- | --- | ---: | ---: | ---: |
| Volume | Numeric | 0 | 0 | 2,513 |
| Ticker | Text | 0 | 0 | 1 |
| MarketOpen | Numeric | 0 | 0 | 2,304 |
| MarketClose | Numeric | 0 | 0 | 2,322 |
| Low | Numeric | 0 | 0 | 2,343 |
| High | Numeric | 0 | 0 | 2,333 |
| Date | Datetime | 0 | 0 | 2,513 |

<table><tr><td align="center"><a href="images/screenshot-47.png"><img src="images/screenshot-47.png" alt="Screenshot 47: Predictive analysis model creation." width="1100"></a></td></tr></table>

<p><sub><strong>Screenshot 47:</strong> Predictive analysis model creation.</sub></p>

<table><tr><td align="center"><a href="images/screenshot-48.png"><img src="images/screenshot-48.png" alt="Screenshot 48: Dataset selected for Version 1." width="1100"></a></td></tr></table>

<p><sub><strong>Screenshot 48:</strong> Dataset selected for Version 1.</sub></p>

<table><tr><td align="center"><a href="images/screenshot-49.png"><img src="images/screenshot-49.png" alt="Screenshot 49: Detected types and data quality statistics." width="1100"></a></td></tr></table>

<p><sub><strong>Screenshot 49:</strong> Detected types and data quality statistics.</sub></p>

### 4.2 Configuring the forecast

I selected `MarketClose` as the target. Canvas recommended time-series forecasting. I configured `Ticker` as the item ID, `Date` as the timestamp, and a 30-day forecast horizon. The optional grouping field was left empty. The single item identifier distinguishes the series from the observations that compose it.

| Setting | Last visually verified configuration |
| --- | --- |
| Model | `SY-AAPL-Forecasting` |
| Version | 1 |
| Target | MarketClose |
| Item ID | Ticker |
| Timestamp | Date |
| Forecast horizon | 30 days |
| Group column | None |
| Holiday schedule | Disabled in the captured configuration |

The final holiday setting immediately before training was not captured separately. I therefore report the last observed setting rather than assert that an unverified change was applied.

<table><tr><td align="center"><a href="images/screenshot-50.png"><img src="images/screenshot-50.png" alt="Screenshot 50: MarketClose target and recommended model type." width="1100"></a></td></tr></table>

<p><sub><strong>Screenshot 50:</strong> MarketClose target and recommended model type.</sub></p>

<table><tr><td align="center"><a href="images/screenshot-51.png"><img src="images/screenshot-51.png" alt="Screenshot 51: Item ID, timestamp and 30-day forecasting horizon." width="1021"></a></td></tr></table>

<p><sub><strong>Screenshot 51:</strong> Item ID, timestamp and 30-day forecasting horizon.</sub></p>

### 4.3 Objective metric and candidate algorithms

I retained the default objective metric, Average Weighted Quantile Loss (Avg. wQL). Quantile loss evaluates probabilistic predictions by penalizing errors differently according to the desired quantile. Averaging weighted quantile losses provides a measure of forecast fit across the requested distribution rather than considering only a point estimate.

| Metric | Meaning |
| --- | --- |
| Avg. wQL | Average weighted quantile loss across evaluated quantiles |
| MAPE | Mean absolute percentage error |
| WAPE | Absolute forecast error relative to total absolute actual values |
| RMSE | Root mean squared error, in target units |
| MASE | Absolute error scaled against a naïve reference forecast |

Lower values are generally better. Percentage-based measures require care when actual values are zero or near zero.

<table><tr><td align="center"><a href="images/screenshot-52.png"><img src="images/screenshot-52.png" alt="Screenshot 52: Available objective metrics and default Avg. wQL." width="1092"></a></td></tr></table>

<p><sub><strong>Screenshot 52:</strong> Available objective metrics and default Avg. wQL.</sub></p>

![Conceptual illustration of probabilistic forecasts and Avg. wQL.](images/sagemaker-avg-wql.svg)

*Conceptual illustration of probabilistic forecasts and Avg. wQL.*

The algorithm configuration listed six candidates. I retained all six in the visible settings, noting that manual algorithm selection applies to Standard build. The actual algorithm composition selected during Quick build was not verified, so I do not claim that all six were trained.

| Algorithm | Method and typical use |
| --- | --- |
| CNN-QR | Convolutional neural network for quantile prediction; useful across many series |
| DeepAR+ | Recurrent probabilistic forecasting across related series |
| Prophet | Additive trend and seasonality model |
| ARIMA | Autoregressive integrated moving average; historical dependencies |
| NPTS | Non-parametric time series; sparse or intermittent signals |
| ETS | Exponential smoothing for level, trend and seasonal patterns |

Statistical approaches can be suitable for single-series forecasting, but suitability must be tested empirically.

<table><tr><td align="center"><a href="images/screenshot-53.png"><img src="images/screenshot-53.png" alt="Screenshot 53: Available time-series algorithms and Standard build selection notice." width="1100"></a></td></tr></table>

<p><sub><strong>Screenshot 53:</strong> Available time-series algorithms and Standard build selection notice.</sub></p>

![Available forecasting algorithm families.](images/sagemaker-algorithms.svg)

*Available forecasting algorithm families.*

### 4.4 Probabilistic forecast configuration

I retained P10, P50 and P90. For calibrated forecasts, a P10 estimate is at the 10th percentile of the predicted distribution and P90 at the 90th percentile. P50 is the median, not necessarily the mean. P10 to P90 describes a nominal central 80% prediction interval; it is not a guarantee or a confidence interval for a model parameter.

<table><tr><td align="center"><a href="images/screenshot-54.png"><img src="images/screenshot-54.png" alt="Screenshot 54: Default P10, P50 and P90 quantiles." width="971"></a></td></tr></table>

<p><sub><strong>Screenshot 54:</strong> Default P10, P50 and P90 quantiles.</sub></p>

![Conceptual probability distribution and forecast quantiles.](images/sagemaker-quantiles.svg)

*Conceptual probability distribution and forecast quantiles.*

### 4.5 Input selection and calendar handling

The four additional numeric fields were marked with Future Values warnings. Future closing-price prediction cannot assume that the corresponding future high, low, volume or opening price is known. Including realized future values would create a risk of data leakage. I reviewed the resampling options but did not commit a resampling transformation. Linear interpolation uses surrounding values, including later observations, and can introduce look-ahead bias if applied before a chronological validation split.

I excluded the four related numeric columns in the captured model recipe to examine a simpler closing-price baseline. The original CSV in S3 remained unchanged. The last captured Build page showed these four drop-column steps, with `Ticker`, `Date` and `MarketClose` retained. A subsequent pre-training feature inventory was not captured, so the final inclusion of those optional columns is not independently established.

<table><tr><td align="center"><a href="images/screenshot-55.png"><img src="images/screenshot-55.png" alt="Screenshot 55: Assigned forecast roles and future-value warnings." width="1100"></a></td></tr></table>

<p><sub><strong>Screenshot 55:</strong> Assigned forecast roles and future-value warnings.</sub></p>

![Conceptual resampling and interpolation; no transformation applied.](images/sagemaker-resampling.svg)

*Conceptual resampling and interpolation; no transformation applied.*

<table><tr><td align="center"><a href="images/screenshot-56.png"><img src="images/screenshot-56.png" alt="Screenshot 56: Last captured model recipe with four dropped optional columns." width="1100"></a></td></tr></table>

<p><sub><strong>Screenshot 56:</strong> Last captured model recipe with four dropped optional columns.</sub></p>

![Roles of the three essential forecast attributes in the captured recipe.](images/sagemaker-input.svg)

*Roles of the three essential forecast attributes in the captured recipe.*

### 4.6 Initiating Quick build

I selected Quick build for the initial model. Quick build favors shorter development cycles; Standard build explores more alternatives and can consume more compute. Both are managed by SageMaker rather than requiring me to launch training EC2 instances. The UI displayed PreTraining and a 14–20 minute expected build duration. This was an estimate, not measured training time.

<table><tr><td align="center"><a href="images/screenshot-57.png"><img src="images/screenshot-57.png" alt="Screenshot 57: Quick build initiation for Version 1." width="1100"></a></td></tr></table>

<p><sub><strong>Screenshot 57:</strong> Quick build initiation for Version 1.</sub></p>

> [!IMPORTANT]
> **SAA-C03 Exam Connection:** Training and inference have separate lifecycles. Managed training resources are provisioned for the job; an inference endpoint can remain active after the training job and application are finished.

> [!TIP]
> **Knowledge check:** Why should the date column not be treated as an ordinary numeric feature? **Answer:** It establishes chronological order. **Reason:** Time-series validation and forecasting depend on preserving temporal relationships and preventing future information from entering past training observations.

---

## 05 Evaluating Model Performance

### 5.1 Successful model build and measured metrics

The Analyze tab displayed the completed Quick build for Version 1 and five evaluation metrics. I reviewed the reported performance rather than assuming that a successful build implied accurate future predictions.

| Metric | Observed value | Interpretation |
| --- | ---: | --- |
| Avg. wQL | 0.130 | Quantile loss on the evaluated forecast |
| MAPE | 0.107 | 10.7% reported mean absolute percentage error |
| WAPE | 0.149 | 14.9% reported weighted absolute percentage error |
| RMSE | 65.635 | Root mean squared error in USD |
| MASE | 0.849 | Scaled error below 1 against the reference naïve method |

The MASE result suggests lower error than the reference method used in that calculation. It does not establish superiority on an independent future period. RMSE is especially sensitive to large deviations, while the percentage metrics can be affected by near-zero observations. I did not independently reproduce the service's evaluation split or measure subsequent realized returns.

<table><tr><td align="center"><a href="images/screenshot-58.png"><img src="images/screenshot-58.png" alt="Screenshot 58: Completed Quick build and actual evaluation metrics." width="1100"></a></td></tr></table>

<p><sub><strong>Screenshot 58:</strong> Completed Quick build and actual evaluation metrics.</sub></p>

> [!TIP]
> **Knowledge check:** Does MAPE of 10.7% mean the model is guaranteed to be 89.3% accurate? **Answer:** No. **Reason:** MAPE is a historical error statistic, not a probability of correct future predictions. Its interpretation depends on the evaluation data and denominator treatment.

---

## 06 Generating and Exporting Forecasts

### 6.1 Single-item prediction

I opened Predict, chose Single prediction and selected `AAPL`. The service displayed the historical reference date December 2, 2026 and the forecast end January 1, 2027. The exported forecast contained 30 future calendar dates, beginning December 3. Canvas rendered historical data and three probabilistic forecasts. No manual production deployment was performed.

| Setting | Value |
| --- | --- |
| Prediction type | Single prediction |
| Item | AAPL |
| Target | MarketClose |
| First forecast date | 2026-12-03 |
| Last forecast date | 2027-01-01 |
| Quantiles | P10, P50, P90 |

<table><tr><td align="center"><a href="images/screenshot-59.png"><img src="images/screenshot-59.png" alt="Screenshot 59: Single prediction for AAPL and forecast curves." width="1100"></a></td></tr></table>

<p><sub><strong>Screenshot 59:</strong> Single prediction for AAPL and forecast curves.</sub></p>

![Full forecast chart exported from Canvas, including historical observations.](images/canvas-full-forecast.png)

*Full forecast chart exported from Canvas, including historical observations.*

### 6.2 Reviewing and exporting prediction values

I switched to table view, downloaded the results as `single_prediction_results.csv`, and opened the file in Excel. The export contained 30 records and four columns (`date`, `P10`, `P50`, `P90`). All three quantiles were populated and ordered from lowest to highest for every date. The following selected values illustrate the actual outputs, including the unusual weekend estimates.

| Date | P10 (USD) | P50 (USD) | P90 (USD) |
| --- | ---: | ---: | ---: |
| 2026-12-03 | 110.216 | 182.997 | 277.261 |
| 2026-12-04 | 250.051 | 304.048 | 330.284 |
| 2026-12-05 | 0 | 0.001 | 98.212 |
| 2026-12-07 | 218.939 | 312.488 | 333.955 |
| 2026-12-12 | -2.305 | 0 | 0.001 |
| 2027-01-01 | 247.735 | 301.853 | 345.881 |

<table><tr><td align="center"><a href="images/screenshot-60.png"><img src="images/screenshot-60.png" alt="Screenshot 60: Canvas forecast table and download control." width="1100"></a></td></tr></table>

<p><sub><strong>Screenshot 60:</strong> Canvas forecast table and download control.</sub></p>

<table><tr><td align="center"><a href="images/screenshot-61.png"><img src="images/screenshot-61.png" alt="Screenshot 61: Exported 30-day forecast opened in Excel." width="751"></a></td></tr></table>

<p><sub><strong>Screenshot 61:</strong> Exported 30-day forecast opened in Excel.</sub></p>

![Actual exported 30-day forecast values; weekends are shaded.](images/sagemaker-actual-forecast.svg)

*Actual exported 30-day forecast values; weekends are shaded.*

### 6.3 Evaluating forecast limitations

The median forecasts on the eight weekend dates were zero or 0.001, and the December 12 lower quantile was negative. The historical chart also displayed zero-like troughs on missing market dates. This is consistent with the missing-date filling behavior documented for SageMaker time-series forecasting, but the exact internal filling operation for this build was not inspected. Neither a zero nor a negative share price is a meaningful stock price forecast. The model also predicted values on calendar holidays, including December 25 and January 1, rather than exclusively on trading sessions.

The implementation demonstrated functional model training and inference. It did not establish a reliable financial model. For a production forecasting system, I would align observations to an exchange trading calendar, avoid using unavailable future covariates, use rolling-origin validation on trading sessions, compare against a last-price or random-walk baseline, and evaluate interval calibration and economically relevant error metrics. A forecast interval describes predictive uncertainty, not an actionable investment signal.

> [!TIP]
> **Knowledge check:** Why can successful inference still yield unusable outputs? **Answer:** Infrastructure correctness and statistical validity are separate. **Reason:** A managed service can successfully execute a model that has learned inappropriate patterns from calendar gaps or other data preparation choices.

---

## 07 Resource Cleanup and Verification

### 7.1 Terminating the application and domain

After completing prediction generation, I logged out of Canvas and verified that its application was in Deleted status. I removed both user profiles and the domain, then emptied and deleted the dedicated SageMaker S3 bucket. The profile, domain and bucket deletions were confirmed during the implementation; the later SageMaker dashboard independently confirmed zero domains and profiles. I preserved the previously established S3 buckets `sy-aws-cloudtrailer` and `sy-awstraining-s3`.

Application shutdown is distinct from removing domain metadata and associated resources. Deleting a domain is not a substitute for checking independent inference endpoints or S3 storage.

<table><tr><td align="center"><a href="images/screenshot-62.png"><img src="images/screenshot-62.png" alt="Screenshot 62: Canvas application in Deleted status." width="1100"></a></td></tr></table>

<p><sub><strong>Screenshot 62:</strong> Canvas application in Deleted status.</sub></p>

### 7.2 Removing dedicated IAM roles

I reviewed the SageMaker-related role inventory and selected five roles associated with the domain timestamp or ID. I removed those dedicated roles while retaining the eleven Service Catalog roles and two service-linked roles, which may be shared by other workloads. IAM role definitions do not themselves create an hourly compute charge.

| Removed role | Purpose |
| --- | --- |
| `AmazonSageMaker-ExecutionRole-20261202T221783` | Primary service execution role |
| `AmazonSagemakerCanvasBedrockRole-20261202T221783` | Canvas Bedrock integration |
| `AmazonSageMakerCanvasEMRSExecutionAccess-20261202T221783` | EMR Serverless integration |
| `SageMakerForBedrock-d-d2qyxbezum9m` | Domain-specific Bedrock access |
| `SageMakerForLambda-d-d2qyxbezum9m` | Domain-specific Lambda access |

<table><tr><td align="center"><a href="images/screenshot-63.png"><img src="images/screenshot-63.png" alt="Screenshot 63: IAM role inventory before cleanup." width="1100"></a></td></tr></table>

<p><sub><strong>Screenshot 63:</strong> IAM role inventory before cleanup.</sub></p>

<table><tr><td align="center"><a href="images/screenshot-64.png"><img src="images/screenshot-64.png" alt="Screenshot 64: Five dedicated roles selected for deletion." width="434"></a></td></tr></table>

<p><sub><strong>Screenshot 64:</strong> Five dedicated roles selected for deletion.</sub></p>

<table><tr><td align="center"><a href="images/screenshot-65.png"><img src="images/screenshot-65.png" alt="Screenshot 65: Thirteen retained SageMaker-related roles." width="1071"></a></td></tr></table>

<p><sub><strong>Screenshot 65:</strong> Thirteen retained SageMaker-related roles.</sub></p>

### 7.3 Identifying and removing residual inference resources

The SageMaker dashboard showed zero domains, user profiles, spaces and Canvas applications, but one endpoint was still InService and one model remained. This illustrates why a cost-aware cleanup must review resources beyond the application or domain. I identified the Canvas-managed endpoint created December 3 at 6:56 AM PST and deleted it. I then deleted the associated model `canvas-model-2026-12-03-14-56-02-291639`. The endpoint name was truncated in the inventory, so I do not reconstruct it.

<table><tr><td align="center"><a href="images/screenshot-66.png"><img src="images/screenshot-66.png" alt="Screenshot 66: Dashboard showing residual endpoint and model." width="1100"></a></td></tr></table>

<p><sub><strong>Screenshot 66:</strong> Dashboard showing residual endpoint and model.</sub></p>

<table><tr><td align="center"><a href="images/screenshot-67.png"><img src="images/screenshot-67.png" alt="Screenshot 67: Active Canvas-managed inference endpoint." width="1100"></a></td></tr></table>

<p><sub><strong>Screenshot 67:</strong> Active Canvas-managed inference endpoint.</sub></p>

<table><tr><td align="center"><a href="images/screenshot-68.png"><img src="images/screenshot-68.png" alt="Screenshot 68: Associated SageMaker model selected." width="1100"></a></td></tr></table>

<p><sub><strong>Screenshot 68:</strong> Associated SageMaker model selected.</sub></p>

The refreshed dashboard showed zero active endpoints and models, as well as zero running training jobs, Canvas applications, notebooks and domains. I also verified that no EFS file systems were present, consistent with the original domain configuration.

<table><tr><td align="center"><a href="images/screenshot-69.png"><img src="images/screenshot-69.png" alt="Screenshot 69: SageMaker dashboard with zero active resource counts." width="1100"></a></td></tr></table>

<p><sub><strong>Screenshot 69:</strong> SageMaker dashboard with zero active resource counts.</sub></p>

### 7.4 Removing the endpoint configuration with AWS CLI

I opened AWS CloudShell and used a read-only command to list endpoint configurations in `us-east-1`. An endpoint configuration is a separate resource definition describing model deployment settings. AWS does not automatically remove it when its endpoint is deleted.

```bash
aws sagemaker list-endpoint-configs --region us-east-1
```

The response identified `canvas-async-endpoint-config-2026-12-03-14-56-03-122455`, created at `2026-12-03T14:56:03.451000+00:00`.

<table><tr><td align="center"><a href="images/screenshot-70.png"><img src="images/screenshot-70.png" alt="Screenshot 70: CLI inventory identifying the residual endpoint configuration." width="920"></a></td></tr></table>

<p><sub><strong>Screenshot 70:</strong> CLI inventory identifying the residual endpoint configuration.</sub></p>

After confirming the associated endpoint was deleted, I ran the following commands:

```bash
aws sagemaker delete-endpoint-config \
  --endpoint-config-name canvas-async-endpoint-config-2026-12-03-14-56-03-122455 \
  --region us-east-1

aws sagemaker list-endpoint-configs --region us-east-1
```

The deletion returned no error, and the subsequent listing returned:

```json
{"EndpointConfigs": []}
```

The empty list independently verified that no endpoint configurations remained in the selected Region.

<table><tr><td align="center"><a href="images/screenshot-71.png"><img src="images/screenshot-71.png" alt="Screenshot 71: Endpoint configuration deletion and empty CLI inventory." width="645"></a></td></tr></table>

<p><sub><strong>Screenshot 71:</strong> Endpoint configuration deletion and empty CLI inventory.</sub></p>

![Recommended dependency-aware cleanup sequence for managed ML resources.](images/sagemaker-cleanup.svg)

*Recommended dependency-aware cleanup sequence for managed ML resources.*

### 7.5 Final resource state

| Resource | Final status / verification |
| --- | --- |
| Canvas application | Deleted; application screenshot |
| Both user profiles and domain | Deleted; dashboard counts zero |
| SageMaker S3 bucket | Emptied and deleted; confirmed during cleanup |
| Five dedicated IAM roles | Deleted; remaining role inventory inspected |
| Shared IAM roles | 13 retained |
| Inference endpoint and model | Deleted; dashboard counts zero |
| Endpoint configuration | Deleted; CLI returned empty list |
| EFS | None reported |
| Training jobs | None in service; dashboard verified |
| Previous S3 buckets | Outside deletion scope |
| CloudWatch log retention and historical billing | Not independently reconciled |

> [!WARNING]
> In a shared account, inspect dependencies and stop active endpoints before removing model artifacts or execution roles. I removed the domain, storage and roles before discovering the residual endpoint; in a production cleanup, the endpoint should be identified and stopped earlier to avoid leaving a workload without dependencies. The observed dashboard confirms no running SageMaker workloads in the selected Region, not a guarantee of a zero AWS bill.

> [!TIP]
> **Knowledge check:** Which resource can continue to generate inference charges after a Canvas domain is removed? **Answer:** An active endpoint. **Reason:** Endpoint compute has its own lifecycle; configurations and model definitions are separate metadata resources.

---

## 08 Cost Analysis and Production Considerations

### 8.1 Pricing dimensions

The primary cost drivers were Canvas workspace session time, managed training compute, asynchronous inference and S3 storage/requests. The AWS pricing page provides regional and instance-dependent rates; the actual training and inference instance types, billable durations, discounts and billing records were not inspected, so exact costs cannot be asserted.

| Component | Example rate or cost basis | Illustrative cost |
| --- | --- | ---: |
| Canvas workspace | AWS pricing example: $1.90/session-hour | 2 hours = $3.80 |
| Training | AWS example rate $2.765/instance-hour; actual SKU not verified | 20 instance-minutes = $0.92 |
| Single time-series prediction | Published regional range $0.408–$0.533/hour; two-hour minimum described | 2 hours at $0.408 = $0.816 |
| S3 Standard | Example $0.023/GB-month | 0.000132 GB × $0.023 ≈ $0.000003/month (input only) |
| S3 requests, CloudWatch | Per request, ingestion and retention | Usage not measured |

An illustrative short-run subtotal at the listed assumptions is approximately **$5.54**, excluding artifacts, additional processing, request charges, tax and credits. This is a pricing scenario, not my actual bill. The publicly listed minimum for single prediction is included conservatively; actual charges depend on the deployed service and billing records. See [Canvas pricing](https://aws.amazon.com/sagemaker/ai/canvas/pricing/) and [SageMaker AI pricing](https://aws.amazon.com/sagemaker/ai/pricing/).

### 8.2 Monthly exposure (730-hour example)

| Scenario | Formula | Estimated cost |
| --- | --- | ---: |
| Workspace continuously active | 730 × $1.90 | $1,387.00 |
| Inference capacity continuously active at example rate | 730 × $0.408 | $297.84 |
| Both continuously active | $1,387 + $297.84 | $1,684.84 |
| Deleted/idle compute | No active instances; previously incurred usage remains billable | $0 ongoing for those removed resources |

Continuous inference is a hypothetical upper-use scenario, not an assertion that Canvas's single-prediction endpoint normally remains active for 730 hours; AWS describes automatic stop after idle time. Storage, logging, and other workloads are not included. No free-tier eligibility was assumed. I would use Cost Explorer and billing usage types to reconcile actual costs after the billing data becomes available.

### 8.3 Production design considerations

| Area | Observed implementation | Production improvement |
| --- | --- | --- |
| Identity | Quick setup execution role | Scoped roles, least privilege, controlled PassRole |
| Network | Public internet access mode | VPC-only design and required VPC endpoints where policy requires |
| Storage | System-managed bucket | Dedicated data/artifact prefixes, encryption and lifecycle controls |
| Data quality | Valid recorded rows | Trading calendar and independent source validation |
| Model validation | Canvas-reported metrics | Rolling-origin evaluation, naive baselines and calibration |
| Inference | Canvas-managed endpoint | Explicit lifetime, monitoring, scaling, automated deletion |
| Cost | Manual cleanup | Budgets, tags, endpoint inventory and retention controls |

---

## 09 Technical Competencies and Exam Review

### 9.1 Technical competencies

I configured a managed ML environment, reviewed service authorization, prepared and imported tabular data, selected forecasting parameters, evaluated probabilistic output and removed temporary resources using the console and CLI. I demonstrated the difference between a working cloud deployment and a trustworthy predictive model.

| Skill | Demonstrated work |
| --- | --- |
| Managed ML architecture | Domain, profile and Canvas application setup |
| IAM | Execution role, managed policies, trust relationship and selective role removal |
| Storage | S3 prefix, CSV upload and service-authorized import |
| Data engineering | Date and numeric normalization, schema and quality checks |
| AutoML | Quick build, target, timestamp, item ID and horizon |
| Evaluation | wQL, MAPE, WAPE, RMSE and MASE interpretation |
| Forecast analysis | Quantile chart and CSV export, limitations identified |
| Operational cost control | Residual endpoint discovery and deletion |
| CLI | Endpoint configuration enumeration, deletion and verification |

### 9.2 SAA-C03 knowledge checks

| Question | Answer | Reason |
| --- | --- | --- |
| Where should training data persist independently of compute? | Amazon S3 | Durable object storage can be accessed using service roles. |
| How should managed training access S3? | IAM execution role | Temporary credentials avoid static keys. |
| What separates user identities inside SageMaker? | User profiles within a domain | Profiles control user-specific application configuration. |
| Does deleting a training job remove endpoint compute? | No | Training and inference have distinct lifecycles. |
| Which resource must be checked after deleting an endpoint? | Endpoint configuration and model | They are separate resource definitions. |
| What proves no endpoint configs remain in a Region? | `list-endpoint-configs` returns an empty list | The read-only API enumerates the remaining configurations. |

### 9.3 Command reference

| Command actually executed | Purpose |
| --- | --- |
| `aws sagemaker list-endpoint-configs --region us-east-1` | List residual deployment configurations |
| `aws sagemaker delete-endpoint-config --endpoint-config-name canvas-async-endpoint-config-2026-12-03-14-56-03-122455 --region us-east-1` | Delete the identified unused definition |
| `aws sagemaker list-endpoint-configs --region us-east-1` | Verify deletion |

### 9.4 Technical conclusion

This implementation demonstrated an end-to-end managed ML workflow and its integration with AWS identity, storage and compute services. I successfully generated probabilistic forecasts and evaluated their practical limitations. The final resource review also established the importance of checking independent inference endpoints and configuration resources rather than assuming domain deletion completes the infrastructure lifecycle.

## References

- [Amazon SageMaker Canvas](https://docs.aws.amazon.com/sagemaker/latest/dg/canvas.html)
- [Time-series forecasts in Canvas](https://docs.aws.amazon.com/sagemaker/latest/dg/canvas-time-series.html)
- [Building custom models](https://docs.aws.amazon.com/sagemaker/latest/dg/canvas-build-model-how-to.html)
- [Advanced model configuration](https://docs.aws.amazon.com/sagemaker/latest/dg/canvas-advanced-settings.html)
- [Forecasting algorithms](https://docs.aws.amazon.com/sagemaker/latest/dg/timeseries-forecasting-algorithms.html)
- [Canvas metric reference](https://docs.aws.amazon.com/sagemaker/latest/dg/canvas-metrics.html)
- [Time-series data format and missing-value filling](https://docs.aws.amazon.com/sagemaker/latest/dg/timeseries-forecasting-data-format.html)
- [Canvas data transformation](https://docs.aws.amazon.com/sagemaker/latest/dg/canvas-transform.html)
- [Endpoint and resource deletion](https://docs.aws.amazon.com/sagemaker/latest/dg/realtime-endpoints-delete-resources.html)
- [DeleteEndpointConfig API](https://docs.aws.amazon.com/sagemaker/latest/APIReference/API_DeleteEndpointConfig.html)
- [Canvas pricing](https://aws.amazon.com/sagemaker/ai/canvas/pricing/)
- [SageMaker AI pricing](https://aws.amazon.com/sagemaker/ai/pricing/)
- [S3 pricing](https://aws.amazon.com/s3/pricing/)
- [Nasdaq AAPL historical quotes](https://www.nasdaq.com/market-activity/stocks/aapl/historical)

