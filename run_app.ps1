cd "app_flask"
pip install -r requirements.txt
$env:PGPASSWORD = 'YOUR PASSWORD'
flask --app app run