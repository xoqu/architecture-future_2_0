terraform {
  required_version = ">= 1.7, < 2.0"

  required_providers {
    yandex = {
      source  = "yandex-cloud/yandex"
      version = "0.145.0"
    }
  }
}

provider "yandex" {
  zone = var.zone
  # YC_TOKEN, YC_CLOUD_ID и YC_FOLDER_ID задаются в окружении.
}

locals {
  pilot_smoke_script = <<-PYTHON
    """Проверки первого запуска приватной ВМ."""

    import stat
    import subprocess
    import sys
    import time
    from pathlib import Path
    from urllib.request import ProxyHandler, build_opener


    NAT_URL = "https://archive.ubuntu.com/ubuntu/dists/noble/Release"
    DISK = Path("/dev/disk/by-id/virtio-pilot-data")
    GIB = 1024**3


    def check_nat():
        opener = build_opener(ProxyHandler({}))
        with opener.open(NAT_URL, timeout=10) as response:
            if response.status != 200:
                raise OSError(f"https_status={response.status}")
        return "https_status=200"


    def check_disk(expected_size):
        if not stat.S_ISBLK(DISK.stat().st_mode):
            raise OSError(f"{DISK} is not a block device")

        size = int(
            subprocess.check_output(
                ["/usr/sbin/blockdev", "--getsize64", str(DISK)], text=True, timeout=5
            )
        )
        if size != expected_size:
            raise OSError(f"size_bytes={size} expected_bytes={expected_size}")
        return f"size_bytes={size}"


    def run_check(name, check, report):
        for attempt in range(5):
            try:
                result = check()
            except (OSError, ValueError, subprocess.SubprocessError) as error:
                if attempt == 4:
                    report(f"PILOT_{name}=FAIL {error}")
                    return False
                time.sleep(5)
            else:
                report(f"PILOT_{name}=PASS {result}")
                return True


    def main():
        expected_size = int(sys.argv[1]) * GIB
        with open("/dev/ttyS0", "w", encoding="ascii", errors="backslashreplace", buffering=1) as serial:
            def report(message):
                print(message, flush=True)
                print(message, file=serial)

            nat_ok = run_check("NAT", check_nat, report)
            disk_ok = run_check("DISK", lambda: check_disk(expected_size), report)
            passed = nat_ok and disk_ok
            report(f"PILOT_SMOKE={'PASS' if passed else 'FAIL'}")
        return 0 if passed else 1


    if __name__ == "__main__":
        sys.exit(main())
  PYTHON

  subnets = {
    app  = cidrsubnet(var.network_cidr, 8, 10)
    data = cidrsubnet(var.network_cidr, 8, 20)
  }

  db_ports = {
    postgresql = 5432
    clickhouse = 8443
  }

  labels = {
    project     = "future-2"
    environment = "pilot"
  }
}

data "yandex_compute_image" "ubuntu" {
  family    = var.image_id == null ? "ubuntu-2404-lts" : null
  image_id  = var.image_id
  folder_id = var.image_id == null ? "standard-images" : null
}

resource "yandex_vpc_network" "pilot" {
  name   = var.name_prefix
  labels = local.labels
}

resource "yandex_vpc_gateway" "nat" {
  name   = "${var.name_prefix}-nat"
  labels = local.labels

  shared_egress_gateway {}
}

resource "yandex_vpc_route_table" "egress" {
  name       = "${var.name_prefix}-egress"
  network_id = yandex_vpc_network.pilot.id
  labels     = local.labels

  static_route {
    destination_prefix = "0.0.0.0/0"
    gateway_id         = yandex_vpc_gateway.nat.id
  }
}

resource "yandex_vpc_subnet" "private" {
  for_each = local.subnets

  name           = "${var.name_prefix}-${each.key}"
  zone           = var.zone
  network_id     = yandex_vpc_network.pilot.id
  route_table_id = yandex_vpc_route_table.egress.id
  v4_cidr_blocks = [each.value]
  labels         = local.labels
}

resource "yandex_vpc_security_group" "common" {
  name       = "${var.name_prefix}-common"
  network_id = yandex_vpc_network.pilot.id
  labels     = local.labels

  ingress {
    description    = "SSH from the connected admin network"
    protocol       = "TCP"
    port           = 22
    v4_cidr_blocks = [var.admin_cidr]
  }

  egress {
    description    = "HTTPS to external services and package repositories"
    protocol       = "TCP"
    port           = 443
    v4_cidr_blocks = ["0.0.0.0/0"]
  }

  egress {
    description    = "Instance metadata for cloud-init"
    protocol       = "TCP"
    port           = 80
    v4_cidr_blocks = ["169.254.169.254/32"]
  }

  dynamic "egress" {
    for_each = toset(["UDP", "TCP"])

    content {
      description    = "DNS to the VPC resolvers"
      protocol       = egress.value
      port           = 53
      v4_cidr_blocks = [for subnet in local.subnets : "${cidrhost(subnet, 2)}/32"]
    }
  }
}

resource "yandex_vpc_security_group" "app" {
  name       = "${var.name_prefix}-app"
  network_id = yandex_vpc_network.pilot.id
  labels     = local.labels

  ingress {
    description    = "HTTPS from the connected users network"
    protocol       = "TCP"
    port           = 443
    v4_cidr_blocks = [var.client_cidr]
  }

  dynamic "egress" {
    for_each = local.db_ports

    content {
      description    = "Access to ${egress.key} in the data subnet"
      protocol       = "TCP"
      port           = egress.value
      v4_cidr_blocks = [local.subnets.data]
    }
  }
}

resource "yandex_vpc_security_group" "data" {
  name       = "${var.name_prefix}-data"
  network_id = yandex_vpc_network.pilot.id
  labels     = local.labels

  dynamic "ingress" {
    for_each = local.db_ports

    content {
      description       = "Access to ${ingress.key} from the application tier"
      protocol          = "TCP"
      port              = ingress.value
      security_group_id = yandex_vpc_security_group.app.id
    }
  }
}

resource "yandex_compute_disk" "data" {
  name   = "${var.name_prefix}-data-storage"
  zone   = var.zone
  type   = "network-ssd"
  size   = var.data_disk_gb
  labels = local.labels
}

resource "yandex_compute_instance" "pilot" {
  for_each = var.vm_sizes

  name        = "${var.name_prefix}-${each.key}"
  zone        = var.zone
  platform_id = "standard-v3"
  labels      = local.labels

  resources {
    cores  = each.value.cores
    memory = each.value.memory_gb
  }

  boot_disk {
    auto_delete = true

    initialize_params {
      image_id = data.yandex_compute_image.ubuntu.id
      type     = "network-hdd"
      size     = each.value.boot_disk_gb
    }
  }

  secondary_disk {
    disk_id     = yandex_compute_disk.data.id
    device_name = "pilot-data"
    auto_delete = false
  }

  network_interface {
    subnet_id = yandex_vpc_subnet.private[each.key].id
    nat       = false
    security_group_ids = [
      yandex_vpc_security_group.common.id,
      yandex_vpc_security_group.app.id,
    ]
  }

  metadata = {
    ssh-keys = "ubuntu:${trimspace(var.ssh_public_key)}"
    user-data = "#cloud-config\n${yamlencode({
      write_files = [{
        path        = "/usr/local/bin/pilot-smoke.py"
        permissions = "0644"
        content     = local.pilot_smoke_script
      }]
      runcmd = [["/usr/bin/python3", "/usr/local/bin/pilot-smoke.py", tostring(var.data_disk_gb)]]
    })}"
  }
}
