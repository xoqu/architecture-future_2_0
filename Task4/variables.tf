variable "name_prefix" {
  description = "Префикс имён ресурсов стенда."
  type        = string

  validation {
    condition     = can(regex("^[a-z][a-z0-9-]{1,28}[a-z0-9]$", var.name_prefix))
    error_message = "Укажите от 3 до 30 символов: строчные латинские буквы, цифры или дефис. Первый символ — буква, последний — буква или цифра."
  }
}

variable "zone" {
  description = "Зона доступности для двух подсетей, виртуальной машины и дисков."
  type        = string
}

variable "image_id" {
  description = "Идентификатор утверждённого образа Ubuntu. При null используется текущий образ семейства ubuntu-2404-lts."
  type        = string
  default     = null
}

variable "network_cidr" {
  description = "Частный IPv4-диапазон /16, из которого выделяются две подсети /24."
  type        = string

  validation {
    condition     = can(regex("^(10\\.[0-9]+|172\\.(1[6-9]|2[0-9]|3[01])|192\\.168)\\.0\\.0/16$", var.network_cidr)) && can(cidrnetmask(var.network_cidr))
    error_message = "Укажите частный сетевой диапазон IPv4 /16, например 10.68.0.0/16."
  }
}

variable "admin_cidr" {
  description = "IPv4 CIDR доверенной сети администраторов, связанной с VPC."
  type        = string

  validation {
    condition     = can(cidrnetmask(var.admin_cidr)) && !endswith(var.admin_cidr, "/0")
    error_message = "Укажите IPv4 CIDR сети администраторов с префиксом от /1 до /32."
  }
}

variable "client_cidr" {
  description = "IPv4 CIDR доверенной сети пользователей, связанной с VPC."
  type        = string

  validation {
    condition     = can(cidrnetmask(var.client_cidr)) && !endswith(var.client_cidr, "/0")
    error_message = "Укажите IPv4 CIDR сети пользователей с префиксом от /1 до /32."
  }
}

variable "vm_sizes" {
  description = "Ресурсы единственной ВМ app. Память и загрузочный диск задаются в ГиБ."
  type = map(object({
    cores        = number
    memory_gb    = number
    boot_disk_gb = number
  }))

  validation {
    condition = toset(keys(var.vm_sizes)) == toset(["app"]) && alltrue([
      for vm in values(var.vm_sizes) :
      vm.cores >= 2 && vm.cores == floor(vm.cores) &&
      vm.memory_gb >= 2 && vm.memory_gb == floor(vm.memory_gb) &&
      vm.boot_disk_gb >= 20 && vm.boot_disk_gb == floor(vm.boot_disk_gb)
    ])
    error_message = "Укажите только app с целыми значениями: не менее 2 ядер, 2 ГиБ памяти и 20 ГиБ загрузочного диска."
  }
}

variable "data_disk_gb" {
  description = "Размер отдельного SSD-диска данных в ГиБ."
  type        = number

  validation {
    condition     = var.data_disk_gb >= 10 && var.data_disk_gb == floor(var.data_disk_gb)
    error_message = "Укажите целый размер диска данных от 10 ГиБ."
  }
}

variable "ssh_public_key" {
  description = "Одна строка публичного ключа OpenSSH для пользователя ubuntu. Задаётся через TF_VAR_ssh_public_key."
  type        = string

  validation {
    condition     = can(regex("^ssh-(ed25519|rsa) [A-Za-z0-9+/=]+( [^\\r\\n]+)?$", trimspace(var.ssh_public_key)))
    error_message = "Укажите публичный ключ OpenSSH формата ssh-ed25519 или ssh-rsa."
  }
}
