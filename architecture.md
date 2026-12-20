# Arquitetura do laboratório

## Diagrama

```text
                         gateway participa das duas redes
                                     │
┌────────────── rede bridge: lab_front ──────────────┐
│                                                    │
│  front-client (A) ── HTTP :8080 ──> gateway (B)   │
│                                      │             │
└──────────────────────────────────────│─────────────┘
                                       │ socat cria uma nova conexão
┌─────────────── rede bridge: lab_back │─────────────┐
│                                      ▼             │
│  back-client (D) ── HTTP :80 ──> back-server (C)  │
│                                                    │
└────────────────────────────────────────────────────┘
```

Fluxo intermediado: `front-client -> gateway -> back-server`.

## Associação às redes

| Container | `lab_front` | `lab_back` | Responsabilidade |
|---|---:|---:|---|
| `front-client` | sim | não | Inicia os testes do segmento frontal |
| `gateway` | sim | sim | Encaminha TCP 8080 para `back-server:80` |
| `back-server` | não | sim | Responde `BACK_SERVER_OK` via HTTP |
| `back-client` | não | sim | Comprova comunicação interna da rede traseira |

## Fluxos observados

1. `front-client -> gateway`: permitido porque ambos estão em `lab_front`.
2. `back-client -> back-server`: permitido porque ambos estão em `lab_back`.
3. `front-client -> back-server`: bloqueado por nome e por IP, pois as redes
   bridge são independentes.
4. `front-client -> gateway:8080 -> back-server:80`: permitido porque `socat`
   recebe uma conexão na rede frontal e cria outra na rede traseira.

O `gateway` tem duas interfaces, mas não habilita encaminhamento IP. Portanto,
ele não faz o Docker rotear automaticamente entre as redes; somente a porta
oferecida pelo processo `socat` atravessa os segmentos.

## Comandos de inspeção

```sh
docker network inspect lab_front
docker network inspect lab_back
docker inspect gateway
docker exec gateway sh -c "tr '\\000' ' ' </proc/1/cmdline"
```

As inspeções devem mostrar o `gateway` nas duas redes e o processo principal:

```text
socat TCP-LISTEN:8080,fork,reuseaddr TCP:back-server:80
```

## Ciclo da demonstração

```sh
./scripts/setup.sh
./scripts/verify.sh
./scripts/cleanup.sh
```

O verificador não altera a topologia. A limpeza ocorre apenas quando solicitada
explicitamente ou ao término das suítes de teste.
