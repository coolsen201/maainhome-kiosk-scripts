const express = require('express');
const path = require('path');
const { exec } = require('child_process');
const fs = require('fs');

const app = express();
const PORT = 5005;

app.use(express.json());
app.use(express.static(path.join(__dirname)));

// Endpoint to confirm station is active
app.post('/api/start-station', (req, res) => {
    console.log('Start Station Clicked - Server is active.');
    res.json({ status: 'success', message: 'Station bridge is online.' });
});

// Endpoint to detect USB drives
app.get('/api/detect-drives', (req, res) => {
    console.log('Scanning for devices...');
    exec('lsblk -do NAME,SIZE,MODEL,TRAN | grep usb', (error, stdout, stderr) => {
        if (error) {
            console.error(`Error detecting drives: ${error}`);
            return res.status(500).json({ status: 'error', message: 'Failed to detect drives.' });
        }
        const lines = stdout.trim().split('\n').filter(line => line);
        const drives = lines.map(line => {
            const parts = line.split(/\s+/);
            return {
                name: parts[0],
                size: parts[1],
                model: parts.slice(2, parts.length - 1).join(' '),
                type: parts[parts.length - 1]
            };
        });
        res.json({ status: 'success', drives });
    });
});

// Endpoint to format drive
app.post('/api/format-drive', (req, res) => {
    const { drive } = req.body;
    const device = `/dev/${drive}`;
    console.log(`Formatting drive: ${device}`);
    
    // Aggressive unmount using lazy flag and forced wipe
    const unmountCmd = `sudo umount -l ${device}* 2>/dev/null || true`;
    const formatCmd = `sudo wipefs --all --force ${device} && sudo parted -s ${device} mklabel msdos`;

    exec(`${unmountCmd} && ${formatCmd}`, (error, stdout, stderr) => {
        if (error) {
            console.error(`Format error: ${error}`);
            let userMsg = stderr || error.message;
            if (userMsg.includes('sudo: a password is required') || userMsg.includes('sudo: a terminal is required')) {
                userMsg = 'Sudo Permission Error. Please run: bash setup_sudo.sh';
            }
            return res.status(500).json({ status: 'error', message: userMsg });
        }
        res.json({ status: 'success', message: `Drive ${device} unmounted, formatted and cleaned.` });
    });
});

const { spawn } = require('child_process');

let currentBurn = {
    percent: 0,
    speed: '',
    bytes: 0,
    total: 17179869184, // 16GB
    status: 'idle',
    error: null
};

// SSE Endpoint for progress
app.get('/api/burn-progress', (req, res) => {
    res.setHeader('Content-Type', 'text/event-stream');
    res.setHeader('Cache-Control', 'no-cache');
    res.setHeader('Connection', 'keep-alive');
    res.flushHeaders();

    const sendProgress = () => {
        res.write(`data: ${JSON.stringify(currentBurn)}\n\n`);
    };

    const interval = setInterval(sendProgress, 1000);
    sendProgress();

    req.on('close', () => clearInterval(interval));
});

// Endpoint to make bootable
app.post('/api/make-bootable', (req, res) => {
    const { drive } = req.body;
    const device = `/dev/${drive}`;
    const imagePath = path.join(__dirname, 'maainhome-master.img');
    
    if (currentBurn.status === 'running') {
        return res.status(400).json({ status: 'error', message: 'A burn is already in progress.' });
    }

    console.log(`Starting OS burn to ${device}...`);
    currentBurn = { percent: 0, speed: '', bytes: 0, total: 17179869184, status: 'running', error: null };

    // Use spawn to capture live progress from dd
    const dd = spawn('sudo', ['dd', `if=${imagePath}`, `of=${device}`, 'bs=64K', 'status=progress', 'conv=fsync']);

    dd.stderr.on('data', (data) => {
        const line = data.toString();
        // Parse "12345678 bytes (12 MB, 12 MiB) copied, 1.0123 s, 12.1 MB/s"
        const match = line.match(/(\d+) bytes/);
        if (match) {
            currentBurn.bytes = parseInt(match[1]);
            currentBurn.percent = Math.floor((currentBurn.bytes / currentBurn.total) * 100);
            
            const speedMatch = line.match(/(\d+\.?\d* \w+\/s)/);
            if (speedMatch) currentBurn.speed = speedMatch[1];
        }
    });

    dd.on('close', (code) => {
        if (code === 0) {
            currentBurn.status = 'success';
            currentBurn.percent = 100;
        } else {
            currentBurn.status = 'error';
            currentBurn.error = `Burn failed with code ${code}`;
        }
    });

    res.json({ status: 'success', message: 'Burn process started.' });
});

// Endpoint to copy app files (Inject Identity)
app.post('/api/copy-app-files', (req, res) => {
    const { drive } = req.body;
    const device = `/dev/${drive}`;
    console.log(`Injecting identity to ${device}...`);
    
    // We can call prepareusb.sh with our new flags, but it might try to do everything.
    // Instead, let's run the specific injection logic or ensure prepareusb handles just this part.
    // For now, let's use a specialized command or call the script with skip-burn if we added that.
    // Implementing inline for clarity in this restoration phase.
    
    const mountPoint = '/tmp/provision_mount';
    const configPath = path.join(__dirname, 'configs', 'cloudflared-config.yaml');
    const servicePath = path.join(__dirname, 'configs', 'maainhome-kiosk.service');
    const initScriptPath = path.join(__dirname, 'configs', 'kiosk-init.sh');

    const script = `
        sudo mkdir -p ${mountPoint}
        sudo mount ${device}2 ${mountPoint} 2>/dev/null || sudo mount ${device}1 ${mountPoint}
        
        # Inject Identity & Environment
        SECURE_KEY="perma_$(head /dev/urandom | tr -dc A-Za-z0-9 | head -c 16)"
        sudo bash -c "echo 'PERMANENT_SECURE_KEY=$SECURE_KEY' > ${mountPoint}/home/maainhome/.env"
        
        # Inject Automatic Tunneling & Activation Scripts
        sudo mkdir -p ${mountPoint}/home/maainhome/.cloudflared
        sudo mkdir -p ${mountPoint}/home/maainhome/scripts
        sudo cp ${configPath} ${mountPoint}/home/maainhome/.cloudflared/config.yml
        sudo cp ${initScriptPath} ${mountPoint}/home/maainhome/scripts/kiosk-init.sh
        sudo chmod +x ${mountPoint}/home/maainhome/scripts/kiosk-init.sh
        
        # Inject & Pre-Enable Systemd Service
        sudo cp ${servicePath} ${mountPoint}/etc/systemd/system/maainhome-kiosk.service
        sudo mkdir -p ${mountPoint}/etc/systemd/system/multi-user.target.wants
        sudo ln -sf /etc/systemd/system/maainhome-kiosk.service ${mountPoint}/etc/systemd/system/multi-user.target.wants/maainhome-kiosk.service
        
        sudo umount ${mountPoint}
        sudo rmdir ${mountPoint}
        echo $SECURE_KEY
    `;

    exec(script, (error, stdout, stderr) => {
        if (error) {
            console.error(`Injection error: ${error}`);
            return res.status(500).json({ status: 'error', message: stderr || error.message });
        }
        res.json({ status: 'success', message: `Identity injected. SECURE_KEY: ${stdout.trim()}` });
    });
});

app.get('/', (req, res) => {
    res.sendFile(path.join(__dirname, 'maainhome-admin.html'));
});

app.listen(PORT, () => {
    console.log('\n🚀 MaainHome USB Admin Bridge is RUNNING!');
    console.log('------------------------------------------');
    console.log(`Open this URL in your browser:`);
    console.log(`http://localhost:${PORT}/maainhome-admin.html`);
    console.log('------------------------------------------\n');
});
