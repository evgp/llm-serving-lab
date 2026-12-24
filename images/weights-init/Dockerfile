# Запасной вариант для кластеров без Image Volumes (WEIGHTS_MODE=initcopy).
# Те же файлы, но рядом лежит busybox, чтобы initContainer мог скопировать их в emptyDir.
# В самом образе весов команды cp нет, запустить его нельзя.
ARG WEIGHTS_IMAGE
FROM ${WEIGHTS_IMAGE} AS weights
FROM busybox:1.37
COPY --from=weights / /weights/
USER 65532:65532
