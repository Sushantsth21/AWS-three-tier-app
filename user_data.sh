#!/bin/bash
dnf install -y httpd
systemctl enable httpd
systemctl start httpd

TOKEN=$(curl -X PUT "http://169.254.169.254/latest/api/token" \
	-H "X-aws-ec2-metadata-token-ttl-seconds: 21600" -s)
AZ=$(curl -H "X-aws-ec2-metadata-token: $TOKEN" \
	"http://169.254.169.254/latest/meta-data/placement/availability-zone" -s)

cat > /var/www/html/index.html <<EOF
<html>
	<body>
		<h1>Availability Zone: $AZ</h1>
		<p>Project: ${project}</p>
	</body>
</html>
EOF

echo "ok" > /var/www/html/health
