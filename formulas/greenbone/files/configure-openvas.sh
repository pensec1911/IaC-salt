# Same steps as upstream compose.yaml's `configure-openvas` service
# (formulas/greenbone/README.md). Runs inside openvas-scanner with
# /mnt = openvas_data_vol and /var/log/openvas = openvas_log_data_vol.
printf "table_driven_lsc = yes\nopenvasd_server = http://openvasd:80\n" > /mnt/openvas.conf
sed "s/127/128/" /etc/openvas/openvas_log.conf | sed 's/gvm/openvas/' > /mnt/openvas_log.conf
chmod 644 /mnt/openvas.conf
chmod 644 /mnt/openvas_log.conf
touch /var/log/openvas/openvas.log
chmod 666 /var/log/openvas/openvas.log
