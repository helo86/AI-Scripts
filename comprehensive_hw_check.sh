#!/bin/bash
# Comprehensive Hardware Health Check & Analysis Script
# Save as: comprehensive_hw_check.sh
# Run as: sudo ./comprehensive_hw_check.sh

RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;36m'
BOLD='\033[1m'
NC='\033[0m'

LOGFILE="/var/log/hw_health_$(date +%Y%m%d_%H%M%S).log"

print_header() {
    echo -e "\n${BLUE}==========================================\n$1\n==========================================${NC}\n"
}

print_subheader() {
    echo -e "\n${BOLD}=== $1 ===${NC}"
}

exec > >(tee -a "$LOGFILE")
exec 2>&1

echo -e "${BOLD}==========================================\nCOMPREHENSIVE HARDWARE HEALTH CHECK\n$(date)\n==========================================${NC}\n"

# SYSTEM INFO
print_header "SYSTEM INFORMATION"
echo "Hostname: $(hostname)"
uname -a
lsb_release -a 2>/dev/null
echo "Uptime: $(uptime)"

# CPU
print_header "CPU INFORMATION"
CPU_MODEL=$(lscpu | grep "Model name" | cut -d':' -f2 | xargs)
CPU_CORES=$(lscpu | grep "^CPU(s):" | awk '{print $2}')
echo "CPU: $CPU_MODEL ($CPU_CORES cores)"
lscpu | grep -E "Architecture|Socket|Thread|MHz"

# TEMPERATURE
print_header "CPU TEMPERATURE"
if command -v sensors &> /dev/null; then
    sensors
    TEMP_MAX=$(sensors | grep -oP 'Package id \d+:\s+\+\K[0-9.]+' | sort -rn | head -1)
    if [ ! -z "$TEMP_MAX" ]; then
        [ $(awk "BEGIN {print ($TEMP_MAX > 80)}") = "1" ] && echo -e "${RED}⚠ HIGH TEMP: $TEMP_MAX°C${NC}" || echo -e "${GREEN}✓ Normal: $TEMP_MAX°C${NC}"
    fi
else
    echo "lm-sensors not installed"
fi

# MEMORY
print_header "MEMORY STATUS"
free -h
MEM_PERCENT=$(free | awk '/^Mem:/ {printf "%.0f", ($3/$2)*100}')
echo "Usage: $MEM_PERCENT%"
[ "$MEM_PERCENT" -gt 90 ] && echo -e "${RED}⚠ HIGH${NC}" || echo -e "${GREEN}✓ Normal${NC}"

mem_errors=$(dmesg | grep -i "memory error\|edac\|mce")
if echo "$mem_errors" | grep -qi "edac.*giving out device"; then
    echo -e "${GREEN}✓ EDAC registered (normal)${NC}"
else
    [ ! -z "$mem_errors" ] && echo -e "${YELLOW}Memory warnings:${NC}\n$mem_errors"
fi

# DISKS
print_header "DISK INFORMATION"
lsblk -o NAME,SIZE,TYPE,MOUNTPOINT
df -h | grep -v tmpfs

DISK_USAGE=$(df / | tail -1 | awk '{print $5}' | sed 's/%//')
[ "$DISK_USAGE" -gt 90 ] && echo -e "${RED}⚠ Disk $DISK_USAGE% full${NC}" || echo -e "${GREEN}✓ Disk usage: $DISK_USAGE%${NC}"

# RAID
print_header "HP SMART ARRAY ANALYSIS"
lspci | grep -i raid

if command -v smartctl &> /dev/null; then
    declare -A DISK_DATA
    DISK_COUNT=0
    
    for sg in /dev/sg*; do
        [ ! -c "$sg" ] && continue
        INFO=$(smartctl -a "$sg" 2>&1)
        
        # Skip DVD/USB
        echo "$INFO" | grep -qi "DVD\|Unknown USB" && continue
        
        # Controller
        if echo "$INFO" | grep -qi "P420"; then
            print_subheader "Controller ($sg)"
            echo "$INFO" | grep -E "Product|Revision|Serial"
            continue
        fi
        
        # Logical Volume
        if echo "$INFO" | grep -qi "LOGICAL VOLUME"; then
            print_subheader "Logical Volume ($sg)"
            echo "$INFO" | grep -E "Capacity|Health"
            continue
        fi
        
        # Physical Disks
        if echo "$INFO" | grep -qi "EH0300FBQDD"; then
            DISK_COUNT=$((DISK_COUNT + 1))
            print_subheader "Physical Disk $DISK_COUNT ($sg)"
            
            SERIAL=$(echo "$INFO" | grep "Serial number" | awk '{print $NF}')
            TEMP=$(echo "$INFO" | grep "Current Drive Temp" | awk '{print $4}')
            HOURS=$(echo "$INFO" | grep "power on time" | awk '{print $6}')
            DEFECTS=$(echo "$INFO" | grep "grown defect" | awk '{print $NF}')
            HEALTH=$(echo "$INFO" | grep "SMART Health" | awk '{print $NF}')
            UNC_READ=$(echo "$INFO" | grep "^read:" | awk '{print $NF}')
            UNC_VERIFY=$(echo "$INFO" | grep "^verify:" | awk '{print $NF}')
            
            DISK_DATA["disk${DISK_COUNT}_serial"]="$SERIAL"
            DISK_DATA["disk${DISK_COUNT}_temp"]="$TEMP"
            DISK_DATA["disk${DISK_COUNT}_defects"]="$DEFECTS"
            DISK_DATA["disk${DISK_COUNT}_health"]="$HEALTH"
            DISK_DATA["disk${DISK_COUNT}_hours"]="$HOURS"
            DISK_DATA["disk${DISK_COUNT}_unc_read"]="$UNC_READ"
            DISK_DATA["disk${DISK_COUNT}_unc_verify"]="$UNC_VERIFY"
            
            echo "Serial: $SERIAL"
            echo "Health: $HEALTH | Temp: ${TEMP}°C"
            echo "Runtime: $HOURS hours"
            echo "Grown Defects: $DEFECTS"
            echo "$INFO" | grep -A 5 "Error counter"
            
            if [ "$DEFECTS" -lt 10 ]; then
                echo -e "${GREEN}✓ HEALTHY${NC}"
            elif [ "$DEFECTS" -lt 50 ]; then
                echo -e "${YELLOW}⚠ MONITOR${NC}"
            else
                echo -e "${RED}⚠ REPLACE SOON${NC}"
            fi
            
            [ ! -z "$UNC_READ" ] && [ "$UNC_READ" -gt 0 ] && echo -e "${RED}⚠ $UNC_READ read errors${NC}"
            [ ! -z "$UNC_VERIFY" ] && [ "$UNC_VERIFY" -gt 0 ] && echo -e "${RED}⚠ $UNC_VERIFY verify errors${NC}"
            echo
        fi
    done
fi

# SYSTEM LOAD
print_header "SYSTEM LOAD"
uptime
ps aux --sort=-%cpu | head -6

# SUMMARY
print_header "COMPREHENSIVE SUMMARY"
echo -e "${BOLD}SYSTEM:${NC} $(hostname) | Uptime: $(uptime -p)"
echo -e "${BOLD}CPU:${NC} $CPU_MODEL ($CPU_CORES cores)"
[ ! -z "$TEMP_MAX" ] && echo -e "${BOLD}CPU Temp:${NC} $TEMP_MAX°C"
echo -e "${BOLD}Memory:${NC} $MEM_PERCENT% used"
echo -e "${BOLD}Disk:${NC} $DISK_USAGE% used"

if [ "$DISK_COUNT" -gt 0 ]; then
    echo -e "\n${BOLD}RAID DISKS:${NC}"
    for i in $(seq 1 $DISK_COUNT); do
        echo "Disk $i: ${DISK_DATA["disk${i}_health"]} | ${DISK_DATA["disk${i}_defects"]} defects | ${DISK_DATA["disk${i}_temp"]}°C"
    done
fi

echo -e "\n${BOLD}ASSESSMENT:${NC}"
CRITICAL=0
WARNINGS=0

[ ! -z "$TEMP_MAX" ] && [ $(awk "BEGIN {print ($TEMP_MAX > 85)}") = "1" ] && CRITICAL=$((CRITICAL + 1))
[ "$MEM_PERCENT" -gt 95 ] && CRITICAL=$((CRITICAL + 1))
[ "$DISK_USAGE" -gt 95 ] && CRITICAL=$((CRITICAL + 1))

for i in $(seq 1 $DISK_COUNT); do
    D="${DISK_DATA["disk${i}_defects"]}"
    [ ! -z "$D" ] && [ "$D" -gt 100 ] && CRITICAL=$((CRITICAL + 1))
    [ ! -z "$D" ] && [ "$D" -gt 50 ] && [ "$D" -le 100 ] && WARNINGS=$((WARNINGS + 1))
done

if [ "$CRITICAL" -gt 0 ]; then
    echo -e "${RED}⚠⚠⚠ CRITICAL ($CRITICAL issues) - Immediate attention needed!${NC}"
elif [ "$WARNINGS" -gt 0 ]; then
    echo -e "${YELLOW}⚠ WARNINGS ($WARNINGS) - Monitor closely${NC}"
else
    echo -e "${GREEN}✓✓✓ HEALTHY - All systems normal${NC}"
fi

echo -e "\n${BOLD}ACTIONS:${NC}"
[ "$DISK_COUNT" -gt 0 ] && for i in $(seq 1 $DISK_COUNT); do
    D="${DISK_DATA["disk${i}_defects"]}"
    [ ! -z "$D" ] && [ "$D" -gt 50 ] && echo "• Replace Disk $i (${DISK_DATA["disk${i}_serial"]}) - $D defects"
done
echo "• Maintain regular backups"
echo "• Schedule weekly checks"

echo -e "\n${BOLD}Log saved to: $LOGFILE${NC}"
echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"