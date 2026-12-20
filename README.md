# Laboratório de comunicação entre redes Docker

## Objetivo

Este projeto demonstra, de forma reproduzível, a criação de quatro containers
distribuídos em duas redes Docker do tipo `bridge`. O cenário comprova a
comunicação dentro de cada rede, o isolamento entre redes diferentes e a
comunicação intermediada por um serviço conectado aos dois segmentos.

## Requisitos

- Docker Engine ou Docker Desktop com o daemon em execução.
- Acesso à internet no primeiro uso para baixar as imagens e pacotes.
- Shell compatível com POSIX, disponível por padrão no macOS e no Linux.

Nenhuma porta é publicada no computador. Toda a demonstração ocorre entre os
containers, nas redes privadas do laboratório.

## Componentes

| Elemento | Função | Rede(s) |
|---|---|---|
| `front-client` (A) | Cliente com `curl` e `ping` para os testes frontais | `lab_front` |
| `gateway` (B) | Serviço intermediário `socat`, porta 8080 | `lab_front` e `lab_back` |
| `back-server` (C) | Servidor Nginx que responde `BACK_SERVER_OK` | `lab_back` |
| `back-client` (D) | Cliente usado para testar o servidor na mesma rede | `lab_back` |

As imagens de cliente e gateway usam `alpine:3.20`, uma base pequena e
adequada para ferramentas de rede. O servidor usa `nginx:alpine`, imagem
oficial que oferece um serviço HTTP simples e identificável.

## Como executar

Na raiz do projeto:

```sh
./scripts/setup.sh
./scripts/verify.sh
./scripts/cleanup.sh
```

`setup.sh` constrói as imagens, cria as redes e inicia os quatro containers.
`verify.sh` é somente leitura: inspeciona o laboratório e executa os testes sem
recriar ou remover recursos. `cleanup.sh` remove somente os recursos que têm o
label `edu.docker-network-lab=true`; recursos homônimos sem esse label são
preservados.

## Comandos principais executados pelo setup

O script automatiza os mesmos comandos que podem ser apresentados e explicados
individualmente durante a demonstração:

```sh
docker build --tag docker-network-lab-client:local client
docker build --tag docker-network-lab-gateway:local gateway
docker build --tag docker-network-lab-server:local server
docker network create --driver bridge --label edu.docker-network-lab=true lab_front
docker network create --driver bridge --label edu.docker-network-lab=true lab_back
docker run --detach --name front-client --network lab_front docker-network-lab-client:local
docker create --name gateway --network lab_front docker-network-lab-gateway:local
docker network connect lab_back gateway
docker run --detach --name back-server --network lab_back docker-network-lab-server:local
docker run --detach --name back-client --network lab_back docker-network-lab-client:local
docker start gateway
```

- `docker build` constrói as imagens próprias dos clientes, gateway e servidor.
- `docker network create` cria cada segmento com o driver `bridge`.
- `docker run` cria e inicia os containers que pertencem a uma única rede.
- `docker create` cria o gateway inicialmente parado na rede frontal.
- `docker network connect` adiciona o gateway à segunda rede.
- `docker start` inicia o gateway somente depois que suas duas conexões de rede
  estão configuradas.

O `setup.sh` também aplica labels de propriedade aos containers e usa os mesmos
nomes mostrados acima. Alguns argumentos de segurança foram omitidos do exemplo
apenas para deixá-lo legível; os comandos completos estão no próprio script.

## Redes, isolamento e encaminhamento

As redes `lab_front` e `lab_back` são bridges distintas e isoladas por padrão.
O Docker não roteia automaticamente o tráfego entre essas duas redes. Apenas
conectar o `gateway` a ambas não transforma o container em um roteador.

A passagem demonstrada neste projeto é um encaminhamento explícito: o processo
`socat` escuta `gateway:8080` na rede frontal e abre uma nova conexão para
`back-server:80` na rede traseira. O cliente frontal recebe a resposta do
servidor por esse serviço, mas continua incapaz de acessar diretamente o nome
ou o endereço IP de `back-server`.

## Verificações automáticas

Uma execução aprovada de `verify.sh` imprime:

```text
ok - Docker lab topology is correct and all containers are running
ok - same-network communication works and direct cross-network access is blocked
ok - gateway explicitly forwards to the isolated back-server
```

A suíte completa cria, verifica e remove o laboratório automaticamente:

```sh
./tests/lab.test.sh
./tests/deliverables.test.sh
```

## Inspeção manual para a apresentação

```sh
docker ps --filter label=edu.docker-network-lab=true
docker network inspect lab_front
docker network inspect lab_back
docker inspect gateway
docker exec front-client ping -c 3 gateway
docker exec back-client curl http://back-server
docker exec front-client curl --max-time 2 http://back-server
docker exec front-client curl http://gateway:8080
```

O acesso direto de `front-client` a `back-server` deve falhar. O acesso por
`gateway:8080` deve retornar `BACK_SERVER_OK`.

## Organização dos arquivos

```text
client/Dockerfile          imagem dos clientes A e D
gateway/Dockerfile         imagem do serviço intermediário B
server/Dockerfile          imagem do servidor C
server/index.html          resposta identificável do servidor
scripts/setup.sh           criação manual das redes e containers
scripts/verify.sh          inspeção e testes somente leitura
scripts/cleanup.sh         remoção segura dos recursos rotulados
tests/lab.test.sh          ciclo completo do laboratório
tests/deliverables.test.sh conferência do pacote de entrega
architecture.md            diagrama e explicação da arquitetura
```

## Limitações e cuidados

- Os nomes dos containers e redes são reservados pelo laboratório. O setup
  aborta se encontrar um recurso homônimo que não pertença ao projeto.
- O primeiro build depende do acesso aos repositórios das imagens e pacotes.
- Não use este laboratório como gateway de produção; ele existe para demonstrar
  isolamento e encaminhamento TCP de forma controlada.
