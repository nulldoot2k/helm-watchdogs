FROM python:3.12-slim
COPY requirements.txt /app/requirements.txt
RUN pip install --no-cache-dir -r /app/requirements.txt
COPY app.py /app/app.py
COPY provider.py /app/provider.py
COPY transit.py /app/transit.py
USER 65532:65532
ENTRYPOINT ["python", "/app/app.py"]
