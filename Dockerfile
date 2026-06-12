# ============================================================
# Dockerfile seguro — HábitoPlus (CarePlus)
# Sprint 4 — Segurança em Containers e Infraestrutura
# ============================================================

# CONTROLE DE SEGURANÇA 1: Usar imagem base oficial, mínima
# e com versão fixada. Imagens "latest" podem introduzir
# mudanças inesperadas e vulnerabilidades sem aviso.
FROM python:3.11-slim

# CONTROLE DE SEGURANÇA 2: Criar usuário não-root dedicado.
# Containers rodando como root representam risco grave, pois
# uma falha no app daria ao atacante privilégios de root
# no host. O usuário "appuser" tem apenas as permissões
# mínimas necessárias para executar a aplicação.
RUN groupadd --gid 1001 appgroup && \
    useradd --uid 1001 --gid appgroup --no-create-home appuser

# CONTROLE DE SEGURANÇA 3: Definir diretório de trabalho
# explícito e isolado, evitando que arquivos da aplicação
# fiquem espalhados em diretórios do sistema.
WORKDIR /app

# Copiar e instalar dependências antes do código fonte
# (aproveita o cache de layers do Docker)
COPY app/requirements.txt .

# CONTROLE DE SEGURANÇA 4: Instalar dependências sem cache
# local (--no-cache-dir) para reduzir o tamanho da imagem
# e a superfície de ataque, e sem permissão de upgrade
# automático de pacotes do sistema que não foram auditados.
RUN pip install --no-cache-dir -r requirements.txt

# Copiar o código da aplicação
COPY app/app.py .

# CONTROLE DE SEGURANÇA 5: Definir ownership dos arquivos
# para o usuário não-root e remover permissões de escrita
# desnecessárias, garantindo que o processo da aplicação
# não possa modificar seus próprios arquivos em execução.
RUN chown -R appuser:appgroup /app && \
    chmod -R 550 /app

# Trocar para o usuário não-root antes de iniciar a aplicação
USER appuser

# Expor porta de forma declarativa (documentação de intenção)
EXPOSE 5000

# CONTROLE DE SEGURANÇA 6 (bônus): Usar ENTRYPOINT em vez
# de CMD para evitar que o comando de inicialização seja
# sobrescrito acidentalmente ao rodar o container.
ENTRYPOINT ["python", "app.py"]