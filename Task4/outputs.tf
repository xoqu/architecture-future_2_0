output "network_id" {
  description = "Идентификатор сети стенда."
  value       = yandex_vpc_network.pilot.id
}

output "private_subnets" {
  description = "Идентификаторы и диапазоны частных подсетей."
  value = {
    for name, subnet in yandex_vpc_subnet.private :
    name => { id = subnet.id, cidr = local.subnets[name] }
  }
}

output "nat_gateway_id" {
  description = "Идентификатор общего шлюза исходящего доступа."
  value       = yandex_vpc_gateway.nat.id
}

output "virtual_machines" {
  description = "Идентификатор, имя и частный IPv4-адрес ВМ app."
  value = {
    for name, vm in yandex_compute_instance.pilot :
    name => { id = vm.id, hostname = vm.name, private_ip = vm.network_interface[0].ip_address }
  }
}

output "data_disk_id" {
  description = "Идентификатор отдельного SSD-диска данных."
  value       = yandex_compute_disk.data.id
}

output "boot_image_id" {
  description = "Идентификатор образа Ubuntu, использованного при расчёте конфигурации."
  value       = data.yandex_compute_image.ubuntu.id
}

output "app_vm_id" {
  description = "Идентификатор ВМ для чтения вывода последовательного порта."
  value       = yandex_compute_instance.pilot["app"].id
}
