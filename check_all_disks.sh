#!/bin/bash
# Detailed Disk Health Check Script
# Run as: sudo ./check_all_disks.sh

RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
CYAN='\033[0;36m'
NC='\033[0m'

echo -e "${CYAN}╔════════════════════════════════════════════════════════╗"
echo -e "║        DETAILED DISK HEALTH CHECK                     ║"
echo -e "╚════════════════════════════════════════════════════════╝${NC}"
echo
echo "Scan started: $(date)"
echo "=========================================="
echo

# Function to analyze disk
analyze_disk() {
    local device=$1
    local disk_name=$2
    
    echo -e "${CYAN}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${NC}"
    echo -e "${CYAN}$disk_name ($device)${NC}"
    echo -e "${CYAN}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${NC}"
    
    smart_data=$(smartctl -a "$device" 2>/dev/null)
    
    # Skip controllers and optical
    if echo "$smart_data" | grep -q "storage array\|RAID\|P420i"; then
        echo -e "${YELLOW}>>> RAID Controller/Array <<<${NC}"
        echo "$smart_data" | grep -E "Vendor|Product|Revision|Serial"
        echo
        return
    fi
    
    if echo "$smart_data" | grep -qi "DVD\|CD-ROM"; then
        echo -e "${YELLOW}>>> Optical Drive - Skipped <<<${NC}"
        echo
        return
    fi
    
    # Basic info
    echo "BASIC INFO:"
    echo "$smart_data" | grep -E "Device Model|Product|Model Number|Serial [Nn]umber|User Capacity|Rotation Rate|Form Factor" | sed 's/^/  /'
    echo
    
    # Health
    echo "HEALTH STATUS:"
    health=$(echo "$smart_data" | grep "SMART.*Health Status" | awk '{print $NF}')
    if [ "$health" = "PASSED" ] || [ "$health" = "OK" ]; then
        echo -e "  ${GREEN}✓ SMART Health: $health${NC}"
    elif [ "$health" = "FAILED" ]; then
        echo -e "  ${RED}✗ SMART Health: FAILED${NC}"
    else
        echo "  SMART Health: $health"
    fi
    echo
    
    # Temperature
    echo "TEMPERATURE:"
    temp=$(echo "$smart_data" | grep -E "Current Drive Temperature|Temperature_Celsius" | head -1)
    if [ ! -z "$temp" ]; then
        temp_val=$(echo "$temp" | grep -oP '\d+' | head -1)
        if [ "$temp_val" -lt 40 ]; then
            echo -e "  ${GREEN}✓ $temp${NC}"
        elif [ "$temp_val" -lt 50 ]; then
            echo -e "  ${GREEN}$temp (Good)${NC}"
        elif [ "$temp_val" -lt 60 ]; then
            echo -e "  ${YELLOW}$temp (Warm)${NC}"
        else
            echo -e "  ${RED}$temp (HOT!)${NC}"
        fi
    else
        echo "  Temperature: Not available"
    fi
    echo
    
    # Power on hours
    echo "USAGE:"
    echo "$smart_data" | grep -E "Power_On_Hours|Accumulated power on time|Start_Stop_Count|Accumulated start-stop" | sed 's/^/  /'
    echo
    
    # Critical attributes
    echo "CRITICAL ATTRIBUTES:"
    echo "$smart_data" | grep -E "Reallocated_Sector|Current_Pending|Offline_Uncorrectable|Reported_Uncorrect|Media_Wearout|Wear_Leveling|Percent_Lifetime" | sed 's/^/  /'
    
    # Grown defects (SAS)
    defects=$(echo "$smart_data" | grep "Elements in grown defect list")
    if [ ! -z "$defects" ]; then
        defect_count=$(echo "$defects" | awk '{print $NF}')
        if [ "$defect_count" -eq 0 ]; then
            echo -e "  ${GREEN}✓ $defects${NC}"
        elif [ "$defect_count" -lt 10 ]; then
            echo -e "  ${GREEN}$defects (Low)${NC}"
        elif [ "$defect_count" -lt 50 ]; then
            echo -e "  ${YELLOW}$defects (Moderate)${NC}"
        else
            echo -e "  ${RED}$defects (HIGH - REPLACE!)${NC}"
        fi
    fi
    echo
    
    # Errors
    echo "ERROR COUNTERS:"
    echo "$smart_data" | grep -A 8 "Error counter log:" | sed 's/^/  /'
    
    read_errors=$(echo "$smart_data" | grep "^read:" | awk '{print $NF}')
    write_errors=$(echo "$smart_data" | grep "^write:" | awk '{print $NF}')
    verify_errors=$(echo "$smart_data" | grep "^verify:" | awk '{print $NF}')
    total_errors=$((${read_errors:-0} + ${write_errors:-0} + ${verify_errors:-0}))
    
    if [ "$total_errors" -gt 0 ]; then
        echo
        echo -e "  ${YELLOW}⚠ Total Uncorrected: $total_errors${NC}"
        [ "${read_errors:-0}" -gt 0 ] && echo -e "    ${YELLOW}- Read: $read_errors${NC}"
        [ "${write_errors:-0}" -gt 0 ] && echo -e "    ${YELLOW}- Write: $write_errors${NC}"
        [ "${verify_errors:-0}" -gt 0 ] && echo -e "    ${YELLOW}- Verify: $verify_errors${NC}"
    else
        echo
        echo -e "  ${GREEN}✓ No uncorrected errors${NC}"
    fi
    echo
    echo
}

# Scan SCSI devices
echo -e "${CYAN}SCANNING /dev/sg* (RAID disks)${NC}"
echo
for sg in /dev/sg*; do
    [ -e "$sg" ] && analyze_disk "$sg" "SCSI $(basename $sg)"
done

# Scan block devices
echo -e "${CYAN}SCANNING /dev/sd* and /dev/nvme*${NC}"
echo
for dev in /dev/sd[a-z] /dev/nvme[0-9]n[0-9]; do
    [ -b "$dev" ] && analyze_disk "$dev" "Block $(basename $dev)"
done

echo -e "${CYAN}╔════════════════════════════════════════════════════════╗${NC}"
echo -e "${CYAN}║                  SCAN COMPLETE                         ║${NC}"
echo -e "${CYAN}╚════════════════════════════════════════════════════════╝${NC}"
echo
echo "Completed: $(date)"