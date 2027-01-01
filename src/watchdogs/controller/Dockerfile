FROM python:3.12-slim
COPY app.py /app/app.py
COPY provider.py /app/provider.py
USER 65532:65532
ENTRYPOINT ["python", "/app/app.py"]
