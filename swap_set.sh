#!/bin/bash
# file: $HOME/swap_set.sh

swap_set() {
  free -h
  while true; do
    read -rp "配置 swap 功能 (Y:覆盖/n:关闭/q:跳过): " input
    case $input in
    [yY])
      read -rp "设置 swap 大小 (单位 MB): " swap_size
      read -rp "设置 vm.swappiness (0-200，越高越积极使用 swap，默认 80): " swappiness
      swappiness=${swappiness:-80}
      if [[ ! $swap_size =~ ^[1-9][0-9]*$ || ! $swappiness =~ ^[0-9]+$ ]] ||
        (( 10#$swappiness > 200 )); then
        echo "请输入正整数大小和 0-200 的 swappiness。"
        continue
      fi
      swappiness=$((10#$swappiness))
      # 清理旧版占用率监控，避免它再次覆盖固定的 swappiness。
      if command -v systemctl >/dev/null 2>&1; then
        systemctl disable --now setup-server-swap.timer 2>/dev/null || true
      fi
      rm -f /etc/systemd/system/setup-server-swap.timer \
        /etc/systemd/system/setup-server-swap.service \
        /usr/local/sbin/setup-server-swap-monitor \
        /etc/setup-server/swap-threshold /etc/setup-server/original-swappiness
      if command -v systemctl >/dev/null 2>&1; then
        systemctl daemon-reload
      fi
      if awk '$1 == "/var/swap" { found = 1 } END { exit !found }' /proc/swaps; then
        if ! swapoff /var/swap; then
          echo "释放 /var/swap 失败，请预留更多物理内存后重试。" >&2
          return 1
        fi
      fi
      if ! { dd if=/dev/zero of=/var/swap bs=1M count="$swap_size" status=none &&
        chmod 600 /var/swap && mkswap /var/swap; }; then
        echo "创建 swap 文件失败。" >&2
        return 1
      fi
      if ! swapon /var/swap; then
        echo "启用 swap 文件失败。" >&2
        return 1
      fi
      sed -i '\|^[[:space:]]*/var/swap[[:space:]]|d' /etc/fstab
      printf '%s\n' '/var/swap none swap sw 0 0' >> /etc/fstab
      if [[ -f /etc/sysctl.conf ]]; then
        sed -i '/^[[:space:]]*vm[.]swappiness[[:space:]]*=/d' /etc/sysctl.conf
      fi
      printf 'vm.swappiness=%s\n' "$swappiness" > /etc/sysctl.d/99-setup-server-swap.conf
      if ! sysctl -w "vm.swappiness=$swappiness"; then
        echo "设置 vm.swappiness 失败。" >&2
        return 1
      fi
      echo "swap 已启用，vm.swappiness=$swappiness。"
      break
      ;;
    [nN])
      if command -v systemctl >/dev/null 2>&1; then
        systemctl disable --now setup-server-swap.timer 2>/dev/null || true
      fi
      if awk '$1 == "/var/swap" { found = 1 } END { exit !found }' /proc/swaps; then
        if ! swapoff /var/swap; then
          echo "释放 /var/swap 失败，请预留更多物理内存后重试。" >&2
          return 1
        fi
      fi
      rm -f /var/swap /etc/setup-server/swap-threshold \
        /etc/setup-server/original-swappiness /etc/sysctl.d/99-setup-server-swap.conf \
        /usr/local/sbin/setup-server-swap-monitor \
        /etc/systemd/system/setup-server-swap.service \
        /etc/systemd/system/setup-server-swap.timer
      sed -i '\|^[[:space:]]*/var/swap[[:space:]]|d' /etc/fstab
      if command -v systemctl >/dev/null 2>&1; then
        systemctl daemon-reload
      fi
      break
      ;;
    [qQ]) break ;;
    *) echo "错误选项：$input" ;;
    esac
  done
}

swap_set
