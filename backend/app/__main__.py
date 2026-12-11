"""`python3 -m app` starts the service with the settings in .env."""

import logging

import uvicorn

from app.config import load_settings
from app.main import create_app

if __name__ == "__main__":
    logging.basicConfig(level=logging.INFO, format="%(asctime)s %(levelname)s %(name)s: %(message)s")
    settings = load_settings()
    # access_log off: request lines would be noise on an SD card, and tokens
    # are in headers, which uvicorn never logs anyway.
    uvicorn.run(create_app(settings), host=settings.host, port=settings.port, access_log=False)
