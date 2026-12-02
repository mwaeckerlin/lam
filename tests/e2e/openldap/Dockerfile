FROM alpine
RUN apk add --no-cache openldap openldap-back-mdb
RUN mkdir -p /run/openldap /var/lib/openldap/openldap-data
RUN chown -R ldap:ldap /run/openldap /var/lib/openldap
COPY slapd.conf /etc/openldap/slapd.conf
EXPOSE 389
# slapd runs as ldap from the start; port 389 needs net.ipv4.ip_unprivileged_port_start=0,
# which docker sets in the network namespace of a container
USER ldap
CMD ["/usr/sbin/slapd", "-d", "0", "-h", "ldap:///", "-f", "/etc/openldap/slapd.conf"]
