# The test client of the e2e stack and the seed of the volumes of an existing
# installation. They run as an unprivileged user: the compose file starts them
# with the user and group of the image under test, which own the volumes.
FROM python:3.12-slim
RUN useradd --system --uid 10001 --no-create-home --shell /usr/sbin/nologin tester
WORKDIR /tests
COPY requirements.txt ./
# pip runs once at build time, as the user of the build
RUN pip install --no-cache-dir --root-user-action=ignore -r requirements.txt
COPY . .
ENV PYTHONDONTWRITEBYTECODE=1 PYTEST_ADDOPTS="-p no:cacheprovider"
USER tester
