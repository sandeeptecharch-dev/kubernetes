# Cloud StorageClass examples

⚠️ **Don't apply these on kind.** They need the cloud's CSI driver, which only exists on that cloud.

They show what a platform team writes on each cloud. Before using one:

1. Check what your cluster already has: `kubectl get storageclass`
2. Check the CSI driver is installed: `kubectl get csidriver`
3. Check the parameters against your cloud's current docs: disk types and options change over time

| File | Cloud | Storage | Access |
|---|---|---|---|
| `aws-ebs-gp3.yaml` | AWS EKS | EBS gp3 block disk, encrypted | RWO |
| `aws-efs.yaml` | AWS EKS | EFS shared file system | RWX |
| `azure-disk-premium.yaml` | Azure AKS | Premium SSD managed disk | RWO |
| `azure-files.yaml` | Azure AKS | Azure Files share | RWX |
| `gke-pd-balanced.yaml` | Google GKE | Balanced persistent disk | RWO |
| `gke-pd-ssd-regional.yaml` | Google GKE | SSD disk replicated across 2 zones | RWO |
