#!/bin/bash

# Script to collect all virtual machines in an Azure subscription and export to CSV

# Get the current subscription ID
SUBSCRIPTION_ID=$(az account show --query id -o tsv)

# Output file
TIMESTAMP=$(date +%Y%m%d%H%M)
OUTPUT_FILE="${TIMESTAMP}_virtual_machines.csv"

# Create CSV header
echo "name,size,resource_group,region,subscription_id, cpu_avg,cpu_max,mem_avg,mem_max,in_flow_avg,in_flow_max" > "$OUTPUT_FILE"

# Calculate date range (last 30 days with 1 hour resolution)
end_time=$(date -u +%Y-%m-%dT%H:%M:%SZ)
start_time=$(date -u -d '30 days ago' +%Y-%m-%dT%H:%M:%SZ)

# Initialize counter
counter=0

# Get all VMs and extract the required information
while read line; do
  counter=$((counter + 1))
  # Parse VM details
  IFS=',' read -r name size rg location <<< "$line"
  echo "$counter: $name from $rg"

#   # Get CPU metrics
  cpu_metrics=$(az monitor metrics list \
    --resource "/subscriptions/$SUBSCRIPTION_ID/resourceGroups/$rg/providers/Microsoft.Compute/virtualMachines/$name" \
    --metric "Percentage CPU" \
    --start-time "$start_time" \
    --end-time "$end_time" \
    --interval PT1H \
    --aggregation Average Maximum \
    --query "value[0].timeseries[0].data[].{time:timeStamp, avg:average, max:maximum}" \
    -o json 2>/dev/null </dev/null | tr -d '\r')
  
#   # Get Memory metrics (Memory Utilization Percentage)
  mem_metrics=$(az monitor metrics list \
    --resource "/subscriptions/$SUBSCRIPTION_ID/resourceGroups/$rg/providers/Microsoft.Compute/virtualMachines/$name" \
    --metric "Available Memory Percentage" \
    --start-time "$start_time" \
    --end-time "$end_time" \
    --interval PT1H \
    --aggregation Average Minimum \
    --query "value[0].timeseries[0].data[].{time:timeStamp, avg:average, min:minimum}" \
    -o json 2>/dev/null </dev/null | tr -d '\r')
  
#   # Get Inbound Flows metrics
  inbound_metrics=$(az monitor metrics list \
    --resource "/subscriptions/$SUBSCRIPTION_ID/resourceGroups/$rg/providers/Microsoft.Compute/virtualMachines/$name" \
    --metric "Inbound Flows" \
    --start-time "$start_time" \
    --end-time "$end_time" \
    --interval PT1H \
    --aggregation Average Maximum \
    --query "value[0].timeseries[0].data[].{time:timeStamp, avg:average, max:maximum}" \
    -o json 2>/dev/null </dev/null | tr -d '\r')
  
#   # Calculate average and max CPU from metrics
  CPU_AVG=$(echo "$cpu_metrics" | jq '[.[].avg | select(. != null)] | (add / length * 100 | round) / 100' 2>/dev/null || echo 0)
  CPU_MAX=$(echo "$cpu_metrics" | jq '[.[].max | select(. != null)] | (max * 100 | round) / 100' 2>/dev/null || echo 0)
  
  # Calculate average and max Memory Utilization from metrics
  MEM_AVG=$(echo "$mem_metrics" | jq '[.[].avg | select(. != null)] | (add / length * 100 | round) / 100' 2>/dev/null || echo 0)
  MEM_MAX=$(echo "$mem_metrics" | jq '[.[].min | select(. != null)] | (min * 100 | round) / 100' 2>/dev/null || echo 0)
  MEM_AVG=$(echo "scale=2; 100 - $MEM_AVG" | bc)
  MEM_MAX=$(echo "scale=2; 100 - $MEM_MAX" | bc)
  
  # Calculate average and max Inbound Flows from metrics
  IN_FLOW_AVG=$(echo "$inbound_metrics" | jq '[.[].avg | select(. != null)] | (add / length * 100 | round) / 100' 2>/dev/null || echo 0)
  IN_FLOW_MAX=$(echo "$inbound_metrics" | jq '[.[].max | select(. != null)] | (max * 100 | round) / 100' 2>/dev/null || echo 0)
  
  # Append metrics to output
  echo "$line,$SUBSCRIPTION_ID,$CPU_AVG,$CPU_MAX,$MEM_AVG,$MEM_MAX,$IN_FLOW_AVG,$IN_FLOW_MAX" >> "$OUTPUT_FILE"
done < <(az vm list --query "[].{name:name, size:hardwareProfile.vmSize, resourceGroup:resourceGroup, location:location}" -o tsv | tr -d '\r' | sed 's/[[:space:]]/,/g')

echo "VM data exported to $OUTPUT_FILE"
echo "Total VMs: $(tail -n +2 $OUTPUT_FILE | wc -l)"


