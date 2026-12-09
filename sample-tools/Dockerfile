FROM python:3.13-slim
RUN pip install --no-cache-dir "mcp==1.30.0"
COPY server.py /app/server.py
WORKDIR /app
EXPOSE 8000
CMD ["python", "server.py"]
