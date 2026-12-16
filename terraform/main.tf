terraform {
  required_providers {
    docker = {
      source  = "kreuzwerker/docker"
      version = "~> 4.7.0"
    }
  }
}

provider "docker" {
  host = "npipe:////./pipe/docker_engine"
}

locals {
  app_env = [
    for line in split("\n", file("${path.module}/../.env")) :
    trimspace(line)
    if trimspace(line) != "" && !startswith(trimspace(line), "#")
  ]

  images = {
    frontend = "localhost:5000/ssed-frontend:1.0.0"
    backend  = "localhost:5000/ssed-backend:1.0.0"
    postgres = "postgres:16-alpine"
    redis    = "redis:7-alpine"
  }
}

resource "docker_network" "app" {
  name   = "terraform-app-net"
  driver = "bridge"
}

resource "docker_volume" "postgres_data" {
  name = "terraform-postgres-data"
}

resource "docker_image" "app" {
  for_each     = local.images
  name         = each.value
  keep_locally = true
}

resource "docker_container" "postgres" {
  name  = "tf-postgres"
  image = docker_image.app["postgres"].image_id
  env   = local.app_env

  networks_advanced {
    name    = docker_network.app.name
    aliases = ["postgres"]
  }

  volumes {
    volume_name    = docker_volume.postgres_data.name
    container_path = "/var/lib/postgresql/data"
  }

  upload {
    file    = "/docker-entrypoint-initdb.d/init.sql"
    content = file("${path.module}/../backend/db/init.sql")
  }

  restart = "unless-stopped"
}

resource "docker_container" "redis" {
  name  = "tf-redis"
  image = docker_image.app["redis"].image_id

  networks_advanced {
    name    = docker_network.app.name
    aliases = ["redis"]
  }

  restart = "unless-stopped"
}

resource "docker_container" "backend" {
  name  = "tf-backend"
  image = docker_image.app["backend"].image_id
  env   = local.app_env

  networks_advanced {
    name    = docker_network.app.name
    aliases = ["backend"]
  }

  depends_on = [
    docker_container.postgres,
    docker_container.redis
  ]

  restart = "unless-stopped"
}

resource "docker_container" "frontend" {
  name  = "tf-frontend"
  image = docker_image.app["frontend"].image_id

  networks_advanced {
    name = docker_network.app.name
  }

  ports {
    internal = 80
    external = 8100
    ip       = "127.0.0.1"
  }

  labels {
    label = "version"
    value = "lab3-v2"
  }

  depends_on = [docker_container.backend]

  restart = "unless-stopped"
}

output "app_url" {
  value = "http://localhost:8100"
}