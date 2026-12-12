name_prefix  = "future2-pilot"
zone         = "ru-central1-a"
network_cidr = "10.68.0.0/16"

# Для существующего стенда сохраните диапазоны первого применения.
admin_cidr  = "10.42.10.0/24"
client_cidr = "10.42.20.0/24"

vm_sizes = {
  app = {
    cores        = 2
    memory_gb    = 4
    boot_disk_gb = 20
  }
}

data_disk_gb = 10
