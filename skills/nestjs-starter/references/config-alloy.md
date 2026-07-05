# Grafana Alloy — config.alloy

This file MUST exist at the project root. compose.yml mounts it into the
Alloy container. Without it, `docker-compose up` fails in production.

Generate this file and replace `<project-name>` with the actual project name.

```hcl
// ═══════════════════════════════════════
// METRICS — Send to Grafana Cloud
// ═══════════════════════════════════════
prometheus.remote_write "metrics_service" {
  endpoint {
    url = env("GRAFANA_PROMETHEUS_URL")
    basic_auth {
      username = env("GRAFANA_PROMETHEUS_USER")
      password = env("GRAFANA_API_KEY")
    }
  }
}

// ═══════════════════════════════════════
// TRACES — Receive OTLP from NestJS app
// ═══════════════════════════════════════
otelcol.receiver.otlp "otlp_receiver" {
  http {
    endpoint = "0.0.0.0:4318"
  }
  output {
    traces = [otelcol.exporter.otlp.grafanacloud.input]
  }
}

otelcol.auth.basic "grafanacloud" {
  username = env("GRAFANA_TEMPO_USER")
  password = env("GRAFANA_API_KEY")
}

otelcol.exporter.otlp "grafanacloud" {
  client {
    endpoint = "tempo-prod-31-prod-eu-west-6.grafana.net:443"
    auth     = otelcol.auth.basic.grafanacloud.handler
  }
}

// ═══════════════════════════════════════
// LOGS — Collect from Docker containers
// ═══════════════════════════════════════
discovery.docker "containers" {
  host = "unix:///var/run/docker.sock"
}

discovery.relabel "docker_logs" {
  targets = discovery.docker.containers.targets

  rule {
    source_labels = ["__meta_docker_container_name"]
    target_label  = "container"
  }
  rule {
    target_label = "instance"
    replacement  = env("EC2_NAME")
  }
  rule {
    target_label = "job"
    replacement  = "<project-name>-docker"
  }
}

loki.source.docker "docker_logs" {
  host       = "unix:///var/run/docker.sock"
  targets    = discovery.relabel.docker_logs.output
  forward_to = [loki.write.grafanacloud.receiver]
}

loki.write "grafanacloud" {
  endpoint {
    url = env("GRAFANA_LOKI_URL")
    basic_auth {
      username = env("GRAFANA_LOKI_USER")
      password = env("GRAFANA_API_KEY")
    }
  }
}

// ═══════════════════════════════════════
// LINUX OS METRICS
// ═══════════════════════════════════════
discovery.relabel "integrations_node_exporter" {
  targets = prometheus.exporter.unix.integrations_node_exporter.targets
  rule {
    target_label = "instance"
    replacement  = env("EC2_NAME")
  }
  rule {
    target_label = "job"
    replacement  = "integrations/node_exporter"
  }
}

prometheus.exporter.unix "integrations_node_exporter" {
  disable_collectors = ["ipvs", "btrfs", "infiniband", "xfs", "zfs"]

  // Drop pseudo-filesystems and Docker overlay mounts — they explode cardinality
  filesystem {
    fs_types_exclude     = "^(autofs|binfmt_misc|bpf|cgroup2?|configfs|debugfs|devpts|devtmpfs|tmpfs|fusectl|hugetlbfs|iso9660|mqueue|nsfs|overlay|proc|procfs|pstore|rpc_pipefs|securityfs|selinuxfs|squashfs|sysfs|tracefs)$"
    mount_points_exclude = "^/(dev|proc|run/credentials/.+|sys|var/lib/docker/.+)($|/)"
    mount_timeout        = "5s"
  }

  // Hide Docker virtual network interfaces so dashboards show only real NICs
  netclass {
    ignored_devices = "^(veth.*|cali.*|[a-f0-9]{15})$"
  }

  netdev {
    device_exclude = "^(veth.*|cali.*|[a-f0-9]{15})$"
  }
}

prometheus.scrape "integrations_node_exporter" {
  targets    = discovery.relabel.integrations_node_exporter.output
  forward_to = [prometheus.relabel.integrations_node_exporter.receiver]
}

prometheus.relabel "integrations_node_exporter" {
  forward_to = [prometheus.remote_write.metrics_service.receiver]
  rule {
    source_labels = ["__name__"]
    regex         = "up|node_cpu_seconds_total|node_memory_MemAvailable_bytes|node_memory_MemTotal_bytes|node_filesystem_avail_bytes|node_filesystem_size_bytes|node_disk_read_bytes_total|node_disk_written_bytes_total|node_network_receive_bytes_total|node_network_transmit_bytes_total|node_load1|node_load5|node_load15|node_memory_MemFree_bytes|node_memory_Cached_bytes|node_memory_Buffers_bytes"
    action        = "keep"
  }
}

// ═══════════════════════════════════════
// NESTJS APP METRICS — Scrape Prometheus
// ═══════════════════════════════════════
prometheus.scrape "<project-name>_backend" {
  targets = [{
    __address__ = "<project-name>-api:3000",
  }]
  metrics_path    = "/api/v1/metrics"
  scrape_interval = "15s"
  job_name        = "node"
  forward_to = [prometheus.remote_write.metrics_service.receiver]
}
```