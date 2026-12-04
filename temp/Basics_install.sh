#!/bin/bash

# Script: basics_install.sh
# Purpose: Install and configure development software with comprehensive error handling
# Exit codes: 0=success, 1=general error, 2=prerequisite check failed

set -o pipefail  # Catch errors in pipes

# Configuration
readonly USER="itzuser"
readonly USER_HOME="/home/$USER"
readonly USER_TEMP_DIR="$USER_HOME/temp"
readonly LOG_DIR="$USER_HOME/logs"
readonly MAIN_LOG_FILE="$LOG_DIR/install_main.log"
readonly BASICS_LOG_FILE="${LOG_DIR}/Basics_install.log"

readonly REPO_DIR="/tmp/post_deploy_repo"
readonly REPO_SCRIPT_DIR="$REPO_DIR/scripts"

readonly ABOUT_FILE="$USER_HOME/about_the_environment.txt"
readonly SOFTWARE_DIR="$USER_HOME/software"
readonly SCRIPT_DIR="$USER_HOME/scripts"

readonly POST_DEPLOY_REPO_DIR="/tmp/post_deploy_repo"
readonly ERROR_LOG="${LOG_DIR}/installation_errors.log"
readonly SCRIPT_NAME=$(basename "$0")

# Color codes for output
readonly RED='\033[0;31m'
readonly GREEN='\033[0;32m'
readonly YELLOW='\033[1;33m'
readonly NC='\033[0m' # No Color



# Error counter
ERROR_COUNT=0

# Logging ABOUT details
about_info() {
    local message="$1"
    echo -e "${GREEN}[INFO]${NC} ${message}"
    echo "[$(date '+%Y-%m-%d %H:%M:%S')] [INFO] ${message}" >> "${ABOUT_FILE}"
}


# Logging functions
log_info() {
    local message="$1"
    echo -e "${GREEN}[INFO]${NC} ${message}"
    echo "[$(date '+%Y-%m-%d %H:%M:%S')] [INFO] ${message}" >> "${BASICS_LOG_FILE}"
}

log_error() {
    local message="$1"
    echo -e "${RED}[ERROR]${NC} ${message}" >&2
    echo "[$(date '+%Y-%m-%d %H:%M:%S')] [ERROR] ${message}" >> "${ERROR_LOG}"
    ((ERROR_COUNT++))
}

log_warning() {
    local message="$1"
    echo -e "${YELLOW}[WARNING]${NC} ${message}"
    echo "[$(date '+%Y-%m-%d %H:%M:%S')] [WARNING] ${message}" >> "${BASICS_LOG_FILE}"
}

# Error handler
error_exit() {
    local message="$1"
    local exit_code="${2:-1}"
    log_error "${message}"
    log_error "Script failed at line ${BASH_LINENO[0]}"
    exit "${exit_code}"
}

# Cleanup function
cleanup() {
    if [ $? -ne 0 ]; then
        log_warning "Script interrupted or failed. Check ${ERROR_LOG} for details."
    fi
}

trap cleanup EXIT

# Check if command exists
command_exists() {
    command -v "$1" >/dev/null 2>&1
}

# Check prerequisites
check_prerequisites() {
    log_info "Checking prerequisites..."
    
    local missing_prereqs=0
    
    # Check for sudo access
    if ! sudo -n true 2>/dev/null; then
        log_error "Script requires sudo privileges"
        ((missing_prereqs++))
    fi
    
    # Check for required commands
    local required_commands=("wget" "rpm" "yum")
    for cmd in "${required_commands[@]}"; do
        if ! command_exists "$cmd"; then
            log_error "Required command not found: $cmd"
            ((missing_prereqs++))
        fi
    done
    
    # Check internet connectivity
    if ! ping -c 1 github.com >/dev/null 2>&1; then
        log_warning "Cannot reach github.com - internet connectivity may be limited"
    fi
    
    if [ $missing_prereqs -gt 0 ]; then
        error_exit "Prerequisites check failed. Missing $missing_prereqs requirement(s)." 2
    fi
    
    log_info "Prerequisites check passed"
}

# Safe directory creation and navigation
setup_software_directory() {
    log_info "Setting up software directory: ${SOFTWARE_DIR}"
    
    if [ -d "${SOFTWARE_DIR}" ]; then
        log_warning "Directory ${SOFTWARE_DIR} already exists"
    else
        if ! mkdir -p "${SOFTWARE_DIR}"; then
            error_exit "Failed to create directory: ${SOFTWARE_DIR}"
        fi
    fi
    
    if ! cd "${SOFTWARE_DIR}"; then
        error_exit "Failed to change to directory: ${SOFTWARE_DIR}"
    fi
    
    # Initialize log files
    echo "=== Software Installation Log ===" > "${BASICS_LOG_FILE}"
    echo "Started: $(date)" >> "${BASICS_LOG_FILE}"
    echo "" > "${ERROR_LOG}"
    
    log_info "Software directory setup complete"
}

# Safe directory creation and navigation
setup_script_directory() {
    log_info "Setting up software directory: ${SCRIPT_DIR}"
    
    if [ -d "${SCRIPT_DIR}" ]; then
        log_warning "Directory ${SCRIPT_DIR} already exists"
    else
        if ! mkdir -p "${SCRIPT_DIR}"; then
            error_exit "Failed to create directory: ${SCRIPT_DIR}"
        fi
    fi
    
    if ! cd "${SCRIPT_DIR}"; then
        error_exit "Failed to change to directory: ${SCRIPT_DIR}"
    fi
    
    # Initialize log files
    echo "=== Software Installation Log ===" > "${BASICS_LOG_FILE}"
    echo "Started: $(date)" >> "${BASICS_LOG_FILE}"
    echo "" > "${ERROR_LOG}"
    
    log_info "Script directory setup complete"
}



# Download file with retry logic
download_file() {
    local url="$1"
    local output_file="$2"
    local max_retries=3
    local retry_count=0
    
    log_info "Downloading: ${url}"
    
    while [ $retry_count -lt $max_retries ]; do
        if wget --timeout=30 --tries=3 -q -O "${output_file}" "${url}" 2>&1 | tee -a "${BASICS_LOG_FILE}"; then
            if [ -f "${output_file}" ] && [ -s "${output_file}" ]; then
                log_info "Download successful: ${output_file}"
                return 0
            else
                log_error "Downloaded file is empty or missing: ${output_file}"
            fi
        fi
        
        ((retry_count++))
        if [ $retry_count -lt $max_retries ]; then
            log_warning "Download failed, retrying (${retry_count}/${max_retries})..."
            sleep 5
        fi
    done
    
    log_error "Failed to download after ${max_retries} attempts: ${url}"
    return 1
}

# Install RPM package
install_rpm() {
    local rpm_file="$1"
    local package_name="$2"
    
    log_info "Installing RPM: ${rpm_file}"
    
    if [ ! -f "${rpm_file}" ]; then
        log_error "RPM file not found: ${rpm_file}"
        return 1
    fi
    
    if sudo rpm -i "${rpm_file}" 2>&1 | tee -a "${BASICS_LOG_FILE}"; then
        log_info "Successfully installed: ${package_name}"
        return 0
    else
        log_error "Failed to install RPM: ${rpm_file}"
        return 1
    fi
}

# Step 1: Verify Git installation
verify_git() {
    log_info "Step 1: Verifying Git installation"
    
    if command_exists git; then
        local git_version=$(git --version 2>&1)
        echo "Git version: ${git_version}" >> "${BASICS_LOG_FILE}"
        log_info "Git is installed: ${git_version}"
    else
        log_error "Git is not installed"
        return 1
    fi
}

# Step 2: Install Java SDKs
## Step 2.1: Install Java 8
install_java8() {
    log_info "Step 2: Installing Java 8 (IBM Semeru)"
    
    local java8_package="ibm-semeru-open-8-jdk"
    local java8_url="https://github.com/ibmruntimes/semeru8-binaries/releases/download/jdk8u482-b08_openj9-0.57.0/ibm-semeru-open-8-jdk-1.8.0.482.b08_0.57.0-1.x86_64.rpm"
    local java8_rpm="ibm-semeru-open-8-jdk-1.8.0.482.b08_0.57.0-1.x86_64.rpm"
    
    # Check if Java 8 is already installed
    if rpm -q "${java8_package}" >/dev/null 2>&1; then
        local installed_version=$(rpm -q "${java8_package}")
        log_info "Java 8 is already installed: ${installed_version}"
        echo "Java 8 already installed: ${installed_version}" >> "${BASICS_LOG_FILE}"
        return 0
    fi
    
    if ! download_file "${java8_url}" "${java8_rpm}"; then
        log_error "Failed to download Java 8"
        return 1
    fi
    
    if ! install_rpm "${java8_rpm}" "Java 8"; then
        log_error "Failed to install Java 8"
        return 1
    fi
    
    # Create Java 8 setup script
    echo "#!/bin/bash" > $SCRIPT_DIR/set_Java8_temp.sh
    echo "export JAVA_HOME=/usr/lib/jvm/ibm-semeru-open-8-jdk" >> $SCRIPT_DIR/set_Java8_temp.sh
    echo 'export PATH=$JAVA_HOME/bin:$PATH' >> $SCRIPT_DIR/set_Java8_temp.sh
    echo "java -version" >> $SCRIPT_DIR/set_Java8_temp.sh
    # Give permission to all users to execute script 
    chmod a+x $SCRIPT_DIR/set_Java8_temp.sh

    # Verify installation
    if command_exists java; then
        local java_version=$(/usr/lib/jvm/ibm-semeru-open-8-jdk/bin/java -version 2>&1)
        echo "Java version after Java 8 install: ${java_version}" >> "${BASICS_LOG_FILE}"
        log_info "Java 8 installation verified"
    else
        log_error "Java command not found after installation"
        return 1
    fi
}

## Step 2.2: Install Java 17
install_java17() {
    log_info "Step 2: Installing Java 17 (IBM Semeru)"
    
    local java17_package="ibm-semeru-open-17-jdk"
    local java17_url="https://github.com/ibmruntimes/semeru17-binaries/releases/download/jdk-17.0.19.0/ibm-semeru-open-17-jdk-17.0.19.0-1.x86_64.rpm"
    local java17_rpm="ibm-semeru-open-17-jdk-17.0.19.0-1.x86_64.rpm"
    
    # Check if Java 17 is already installed
    if rpm -q "${java17_package}" >/dev/null 2>&1; then
        local installed_version=$(rpm -q "${java17_package}")
        log_info "Java 17 is already installed: ${installed_version}"
        echo "Java 17 already installed: ${installed_version}" >> "${BASICS_LOG_FILE}"
        return 0
    fi
    
    if ! download_file "${java17_url}" "${java17_rpm}"; then
        log_error "Failed to download Java 17"
        return 1
    fi
    
    if ! install_rpm "${java17_rpm}" "Java 17"; then
        log_error "Failed to install Java 17"
        return 1
    fi
    
    # Create Java 17 setup script
    echo "#!/bin/bash" > $SCRIPT_DIR/set_Java17_temp.sh
    echo "export JAVA_HOME=/usr/lib/jvm/ibm-semeru-open-17-jdk" >> $SCRIPT_DIR/set_Java17_temp.sh
    echo 'export PATH=$JAVA_HOME/bin:$PATH' >> $SCRIPT_DIR/set_Java17_temp.sh
    echo "java -version" >> $SCRIPT_DIR/set_Java17_temp.sh
    # Give permission to all users to execute script 
    chmod a+x $SCRIPT_DIR/set_Java17_temp.sh

    # Verify installation
    if command_exists java; then
        local java_version=$(/usr/lib/jvm/ibm-semeru-open-17-jdk/bin/java -version 2>&1)
        echo "Java version after Java 17 install: ${java_version}" >> "${BASICS_LOG_FILE}"
        log_info "Java 17 installation verified"
    else
        log_error "Java command not found after installation"
        return 1
    fi
}


## Step 2.3: Install Java 21
install_java21() {
    log_info "Step 3: Installing Java 21 (IBM Semeru)"
    
    local java21_package="ibm-semeru-open-21-jdk"
    local java21_url="https://github.com/ibmruntimes/semeru21-binaries/releases/download/jdk-21.0.10%2B7_openj9-0.57.0/ibm-semeru-open-21-jdk-21.0.10.7_0.57.0-1.x86_64.rpm"
    local java21_rpm="ibm-semeru-open-21-jdk-21.0.10.7_0.57.0-1.x86_64.rpm"
    
    # Check if Java 21 is already installed
    if rpm -q "${java21_package}" >/dev/null 2>&1; then
        local installed_version=$(rpm -q "${java21_package}")
        log_info "Java 21 is already installed: ${installed_version}"
        echo "Java 21 already installed: ${installed_version}" >> "${BASICS_LOG_FILE}"
        return 0
    fi
    
    if ! download_file "${java21_url}" "${java21_rpm}"; then
        log_error "Failed to download Java 21"
        return 1
    fi
    
    if ! install_rpm "${java21_rpm}" "Java 21"; then
        log_error "Failed to install Java 21"
        return 1
    fi

    # Create Java 21 setup script
    echo "#!/bin/bash" > $SCRIPT_DIR/set_Java21_temp.sh
    echo "export JAVA_HOME=/usr/lib/jvm/ibm-semeru-open-21-jdk" >> $SCRIPT_DIR/set_Java21_temp.sh
    echo 'export PATH=$JAVA_HOME/bin:$PATH' >> $SCRIPT_DIR/set_Java21_temp.sh
    echo "java -version" >> $SCRIPT_DIR/set_Java21_temp.sh
    # Give permission to all users to execute script 
    chmod a+x $SCRIPT_DIR/set_Java21_temp.sh

    # Verify installation
    if command_exists java; then
        local java_version=$(/usr/lib/jvm/ibm-semeru-open-21-jdk/bin/java -version 2>&1)
        echo "Java version after Java 21 install: ${java_version}" >> "${BASICS_LOG_FILE}"
        log_info "Java 21 installation verified"
    else
        log_error "Java command not found after installation"
        return 1
    fi
    
    # List installed JVMs
    log_info "Listing installed JVMs:"
    if [ -d "/usr/lib/jvm/" ]; then
        ls -lrt /usr/lib/jvm/ibm-semeru* >> "${BASICS_LOG_FILE}" 2>&1
    else
        log_warning "JVM directory not found: /usr/lib/jvm/"
    fi
}

# Step 3: Install Maven
install_maven() {
    log_info "Step 3: Installing Maven (silent mode)"
    
    # if ! sudo yum module -y -q enable maven:3.8 >> "${BASICS_LOG_FILE}" 2>&1; then
    if ! sudo yum module -y -q enable maven:3.9 >> "${BASICS_LOG_FILE}" 2>&1; then
        log_error "Failed to enable Maven module"
        return 1
    fi
    
    if ! sudo yum install -y -q maven >> "${BASICS_LOG_FILE}" 2>&1; then
        log_error "Failed to install Maven"
        return 1
    fi
    
    # Verify installation
    if command_exists mvn; then
        local mvn_version=$(mvn --version 2>&1)
        echo "Maven version: ${mvn_version}" >> "${BASICS_LOG_FILE}"
        log_info "Maven installation verified: ${mvn_version}"
    else
        log_error "Maven command not found after installation"
        return 1
    fi
}

# Step 4: Install Visual Studio Code and plugins
## Step 4.1: Install Visual Studio Code
install_vscode() {
    log_info "Step 4.1: Installing Visual Studio Code"
    
    local vscode_package="code"
    
    local vscode_url="https://vscode.download.prss.microsoft.com/dbazure/download/stable/1b6a188127eeaf9194f945eb6eb89a657e93c54c/code-1.130.0-1784734628.el8.x86_64.rpm"
    local vscode_rpm="code-1.130.0-1784734628.el8.x86_64.rpm"
    
    # Check if VS Code is already installed
    if rpm -q "${vscode_package}" >/dev/null 2>&1; then
        local installed_version=$(rpm -q "${vscode_package}")
        log_info "VS Code is already installed: ${installed_version}"
        echo "VS Code already installed: ${installed_version}" >> "${BASICS_LOG_FILE}"
        return 0
    fi
    
    if ! download_file "${vscode_url}" "${vscode_rpm}"; then
        log_error "Failed to download VS Code"
        return 1
    fi
    
    if ! install_rpm "${vscode_rpm}" "Visual Studio Code"; then
        log_error "Failed to install VS Code"
        return 1
    fi
    
    # Verify installation
    if command_exists code; then
        local code_version=$(code --version 2>&1)
        echo "VS Code version: ${code_version}" >> "${BASICS_LOG_FILE}"
        log_info "VS Code installation verified"
    else
        log_error "VS Code command not found after installation"
        return 1
    fi
}

## Step 4.2: Install VS Code plugin Liberty Tools (Open-Liberty.liberty-dev-vscode-ext)
install_code_liberty_plugin() {
    log_info "Step 4.2: Installing Liberty Tools Plugin for VS Code"
    
    if ! command_exists code; then
        log_error "VS Code not installed, cannot install Liberty plugin"
        return 1
    fi
    
    local plugin_url="https://Open-Liberty.gallery.vsassets.io/_apis/public/gallery/publisher/Open-Liberty/extension/liberty-dev-vscode-ext/latest/assetbyname/Microsoft.VisualStudio.Services.VSIXPackage"
    local plugin_file="Open-Liberty.liberty-dev-vscode-ext.vsix"
    
    if ! download_file "${plugin_url}" "${plugin_file}"; then
        log_error "Failed to download Liberty Tools plugin"
        return 1
    fi
    
    if code --install-extension "${plugin_file}" 2>&1 | tee -a "${BASICS_LOG_FILE}"; then
        log_info "Liberty Tools plugin installed successfully"
    else
        log_error "Failed to install Liberty Tools plugin"
        return 1
    fi
}

## Step 4.3: Install VS Code plugin AMA Dev Tools (IBM.ama-dev-tools)
install_code_ama_plugin() {
    log_info "Step 4.3: Installing AMA Dev Tools Plugin for VS Code"
    
    if ! command_exists code; then
        log_error "VS Code not installed, cannot install AMA Dev Tools plugin"
        return 1
    fi
    
    local plugin_url="https://IBM.gallery.vsassets.io/_apis/public/gallery/publisher/IBM/extension/ama-dev-tools/latest/assetbyname/Microsoft.VisualStudio.Services.VSIXPackage"
    local plugin_file="IBM.ama-dev-tools.vsix"
    
    if ! download_file "${plugin_url}" "${plugin_file}"; then
        log_error "Failed to download AMA Dev Tools plugin"
        return 1
    fi
    
    if code --install-extension "${plugin_file}" 2>&1 | tee -a "${BASICS_LOG_FILE}"; then
        log_info "AMA Dev Tools plugin installed successfully"
    else
        log_error "Failed to install AMA Dev Tools plugin"
        return 1
    fi
}

# Step 5: Install Podman
install_podman() {
    log_info "Step 5: Installing Podman"
    log_info "Set user namespace to avoid podman error 'cannot clone: No space left on device'"
    echo 'user.max_user_namespaces=49152' | sudo tee /etc/sysctl.d/99-userns.conf
    sudo sysctl -p /etc/sysctl.d/99-userns.conf
    
    # Check if podman is already installed
    if command_exists podman; then
        local podman_version=$(podman --version 2>&1)
        log_warning "Podman is already installed: ${podman_version}"
        echo "Podman version: ${podman_version}" >> "${BASICS_LOG_FILE}"
        return 0
    fi
    
    # Install podman using yum
    if ! sudo yum install -y podman 2>&1 | tee -a "${BASICS_LOG_FILE}"; then
        log_error "Failed to install Podman"
        return 1
    fi
    
    # Verify installation
    if command_exists podman; then
        local podman_version=$(podman --version 2>&1)
        echo "Podman version: ${podman_version}" >> "${BASICS_LOG_FILE}"
        log_info "Podman installation verified: ${podman_version}"
        
        # Configure Podman for rootless mode for itzuser
        log_info "Configuring Podman for user itzuser (rootless mode)..."
        
        # Check if user namespaces are currently enabled
        local current_max_ns=$(cat /proc/sys/user/max_user_namespaces 2>/dev/null || echo "0")
        log_info "Current user.max_user_namespaces: ${current_max_ns}"
        
        if [ "${current_max_ns}" -eq 0 ]; then
            log_warning "User namespaces are disabled in the kernel"
            
            # Enable user namespaces via grub configuration
            log_info "Enabling user namespaces in kernel boot parameters..."
            
            # Check if namespace.unpriv_enable is already in grub config
            if ! grep -q "namespace.unpriv_enable=1" /etc/default/grub 2>/dev/null; then
                log_info "Adding namespace.unpriv_enable=1 to GRUB configuration..."
                
                # Backup grub config
                sudo cp /etc/default/grub /etc/default/grub.backup 2>&1 | tee -a "${BASICS_LOG_FILE}"
                
                # Add namespace parameter to GRUB_CMDLINE_LINUX
                sudo sed -i 's/GRUB_CMDLINE_LINUX="/GRUB_CMDLINE_LINUX="namespace.unpriv_enable=1 /' /etc/default/grub 2>&1 | tee -a "${BASICS_LOG_FILE}"
                
                # Regenerate grub configuration
                log_info "Regenerating GRUB configuration..."
                if [ -f /boot/grub2/grub.cfg ]; then
                    sudo grub2-mkconfig -o /boot/grub2/grub.cfg 2>&1 | tee -a "${BASICS_LOG_FILE}"
                elif [ -f /boot/efi/EFI/redhat/grub.cfg ]; then
                    sudo grub2-mkconfig -o /boot/efi/EFI/redhat/grub.cfg 2>&1 | tee -a "${BASICS_LOG_FILE}"
                fi
                
                log_warning "Kernel boot parameters updated. SYSTEM REBOOT REQUIRED for changes to take effect!"
                echo "*** REBOOT REQUIRED: User namespaces will be enabled after reboot ***" >> "${BASICS_LOG_FILE}"
            fi
        fi
        
        # Set sysctl parameters for user namespaces
        log_info "Configuring sysctl parameters for user namespaces..."
        
        # Create sysctl configuration file
        sudo tee /etc/sysctl.d/99-userns.conf > /dev/null << EOF
# Enable user namespaces for rootless containers
user.max_user_namespaces=28633
kernel.unprivileged_userns_clone=1
EOF
        
        # Apply sysctl settings
        sudo sysctl --system >> "${BASICS_LOG_FILE}" 2>&1
        
        # Try to apply immediately (may not work until reboot)
        sudo sysctl -w user.max_user_namespaces=28633 >> "${BASICS_LOG_FILE}" 2>&1 || log_warning "Could not set user.max_user_namespaces immediately"
        sudo sysctl -w kernel.unprivileged_userns_clone=1 >> "${BASICS_LOG_FILE}" 2>&1 || log_warning "Could not set kernel.unprivileged_userns_clone immediately"
        
        # Verify current settings
        local max_user_ns=$(cat /proc/sys/user/max_user_namespaces 2>/dev/null || echo "0")
        log_info "User namespaces after configuration: ${max_user_ns}"
        echo "user.max_user_namespaces = ${max_user_ns}" >> "${BASICS_LOG_FILE}"
        
        # Configure subuid and subgid for itzuser if not already configured
        if ! grep -q "^itzuser:" /etc/subuid 2>/dev/null; then
            log_info "Configuring subuid for itzuser..."
            echo "itzuser:100000:65536" | sudo tee -a /etc/subuid >> "${BASICS_LOG_FILE}"
        fi
        
        if ! grep -q "^itzuser:" /etc/subgid 2>/dev/null; then
            log_info "Configuring subgid for itzuser..."
            echo "itzuser:100000:65536" | sudo tee -a /etc/subgid >> "${BASICS_LOG_FILE}"
        fi
        
        # Start and enable Podman socket service for the user
        log_info "Enabling Podman user service for itzuser..."
        if sudo -u itzuser systemctl --user enable podman.socket 2>&1 | tee -a "${BASICS_LOG_FILE}"; then
            log_info "Podman user socket service enabled for itzuser"
        else
            log_warning "Failed to enable Podman user socket service (non-critical)"
        fi
        
        # Enable lingering for itzuser (allows user services to run without login)
        log_info "Enabling lingering for itzuser..."
        if sudo loginctl enable-linger itzuser 2>&1 | tee -a "${BASICS_LOG_FILE}"; then
            log_info "Lingering enabled for itzuser"
        else
            log_warning "Failed to enable lingering (non-critical)"
        fi
        
        # Display podman info
        log_info "Podman system information:"
        podman info 2>&1 | head -20 >> "${BASICS_LOG_FILE}"
        
        # Test podman with hello-world as itzuser (optional, non-critical)
        log_info "Testing Podman with hello-world image as itzuser..."
        if sudo -u itzuser podman run --rm hello-world 2>&1 | tee -a "${BASICS_LOG_FILE}"; then
            log_info "Podman test successful for itzuser"
        else
            log_warning "Podman test failed (non-critical - may need system reboot)"
        fi
        
        log_info "Podman is now configured for rootless use by itzuser"
    else
        log_error "Podman command not found after installation"
        return 1
    fi
}


# Main execution
main() {
    # Setup log directory
    log_info "=== Starting Software Installation Script ==="
    log_info "Script: ${SCRIPT_NAME}"
    log_info "User: $(whoami)"
    log_info "Date: $(date)"
    
    # Run prerequisite checks
    check_prerequisites || exit $?
    
    # Setup software directory
    setup_software_directory || exit $?
    
    # Setup software directory
    setup_script_directory || exit $?
        
    # Execute installation steps
    verify_git || log_warning "Git verification failed (non-critical)"
    
    install_java8 || log_error "Java 8 installation failed"
    
    install_java17 || log_error "Java 17 installation failed"
    
    install_java21 || log_error "Java 21 installation failed"
    
    install_maven || log_error "Maven installation failed"
    
    install_vscode || log_error "VS Code installation failed"
    
    install_code_liberty_plugin || log_error "VS Code: Liberty plugin installation failed"
    install_code_ama_plugin || log_error "VS Code: AMA plugin installation failed"
    
    install_podman || log_error "Podman installation failed"
    
    
    # Final summary
    log_info "=== Installation Summary ==="
    log_info "Total errors encountered: ${ERROR_COUNT}"
    
    if [ ${ERROR_COUNT} -eq 0 ]; then
        log_info "All installations completed successfully!"
        echo ""
        log_info "Installation log: ${BASICS_LOG_FILE}"
        cat "${BASICS_LOG_FILE}"
        exit 0
    else
        log_error "Installation completed with ${ERROR_COUNT} error(s)"
        log_error "Check error log: ${ERROR_LOG}"
        exit 1
    fi

    # Create ABOUT File
    about_info "In this file, you can find more details about the installed software"
    about_info "SOFTWARE_DIR: /home/itzuser/software"
    about_info "LOG_DIR: /tmp/post_deploy_repo"
    about_info "POST_DEPLOY_REPO_DIR=/tmp/post_deploy_repo"
    about_info "BASICS_LOG_FILE=${BASICS_LOG_FILE}"
    about_info "ERROR_LOG=${LOG_DIR}/installation_errors.log"


}

# Run main function
main "$@"
