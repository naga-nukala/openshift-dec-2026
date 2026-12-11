# Monitoring with Prometheus lab
# Commands for Step 4, copied from the lab handout.
# Paste them one block at a time.

# MetricsController.java adds two metrics of its own. A Counter only goes up: greetings served, with a lang label. A Timer records how long each /work call takes, with histogram buckets
cd ~/spring-ms
grep -A4 'Timer.builder\|Counter.builder' src/main/java/com/example/springboot/MetricsController.java

# Send traffic in the background for about 6 minutes: every round 1 en greeting and 1 /work call, 1 fr greeting every 2nd round, 1 es greeting every 4th round
URL=http://hello-microservice-jegan.apps.ocp4.palmeto.org
for i in $(seq 400); do
    curl -s "$URL/greet?lang=en"; curl -s "$URL/work"
    [ $((i % 2)) -eq 0 ] && curl -s "$URL/greet?lang=fr"
    [ $((i % 4)) -eq 0 ] && curl -s "$URL/greet?lang=es"
    sleep 0.5
done > /dev/null &
sleep 30
oc exec deploy/hello-microservice -- curl -s localhost:8081/actuator/prometheus \
    | grep -E '^hello_greetings_total|^hello_work_seconds_(count|sum|max)'
