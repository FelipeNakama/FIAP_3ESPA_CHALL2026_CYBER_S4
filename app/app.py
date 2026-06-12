# app.py
# Backend simulado do módulo HábitoPlus — CarePlus
# Sprint 4 — Segurança em Containers e Infraestrutura

from flask import Flask, jsonify, request
import os

app = Flask(__name__)

@app.route("/health", methods=["GET"])
def health():
    return jsonify({"status": "ok", "servico": "HabitoPlus"})

@app.route("/habito", methods=["POST"])
def registrar_habito():
    dados = request.get_json()
    if not dados or not dados.get("tipo"):
        return jsonify({"erro": "Dados obrigatorios ausentes"}), 400
    return jsonify({
        "status": "registrado",
        "habito": dados.get("tipo"),
        "pontos": 10
    }), 201

if __name__ == "__main__":
    porta = int(os.environ.get("PORT", 5000))
    app.run(host="0.0.0.0", port=porta)