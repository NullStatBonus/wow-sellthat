// Run a single CheckThat browser session with isolated sibling addons.
const { spawn } = require('node:child_process')
const { once } = require('node:events')
const fs = require('node:fs')
const { join } = require('node:path')
const { chromium } = require('playwright')

async function replay(ct, client, addons, ...args) {
  if (!['era', 'forever'].includes(client) || !addons) {
    throw Error('Set CLIENT=era or CLIENT=forever and ADDONS to the corresponding Interface/AddOns folder')
  }
  fs.mkdirSync('build', { recursive: true })
  const stage = fs.mkdtempSync('build/market-' + client + '-')
  const render = join(stage, 'render')
  console.log('Private market replay in ' + stage)
  fs.cpSync('SellThat', join(stage, 'SellThat'), { recursive: true })
  fs.cpSync(join(addons, 'Auctionator'), join(stage, 'Auctionator'), { recursive: true })
  if (client === 'forever') {
    fs.mkdirSync(join(stage, 'SellThat_Data'))
    for (const name of ['SellThat_Data_Camelot.toc', 'OutsidePrices.lua']) {
      fs.copyFileSync(join(addons, 'SellThat_Data', name), join(stage, 'SellThat_Data', name))
    }
  }

  const browser = await chromium.launch()
  const run = spawn(ct, ['test', join(stage, 'SellThat'), '--client', client, '--tests', 'tests/market',
    '--name', 'Installed Auctionator market replay', '--ui-source', '--render', render,
    '--live', '--pause-at', 'market-ready', ...args])
  let output = ''
  const done = once(run, 'close')
  try {
    const url = await new Promise((resolve, reject) => {
      done.then(() => reject(Error('CheckThat stopped before market-ready')), reject)
      for (const stream of [run.stdout, run.stderr]) stream.on('data', bytes => {
        output += bytes
        const match = output.match(/CheckThat live: (http:\/\/127\.0\.0\.1:\d+\/\S+)\s/)
        if (match) resolve(new URL(match[1]))
      })
    })
    const page = await browser.newPage({ viewport: {width: 1600, height: 960} })
    await page.route('**/*', r => new URL(r.request().url()).origin === url.origin ? r.continue() : r.abort())
    await page.goto(url.href)
    await page.evaluate(() => window.ctView.ready())
    const scene = page.locator('#scene')
    const scan = scene.getByText('Quick Scan', { exact: true })
    // Text regions are separate from the WoW button that receives the pointer.
    async function clickLabel(label) {
      await label.waitFor()
      const rect = await label.boundingBox()
      await page.mouse.click(rect.x + rect.width / 2, rect.y + rect.height / 2)
      await page.evaluate(() => window.ctView.idle())
    }
    if (!await scan.isVisible()) {
      await page.screenshot({ path: join(stage, 'tabs.png') })
      await clickLabel(scene.getByText('SellThat', { exact: true }).filter({ visible: true }))
      console.log('Opened SellThat from the auction house with Auctionator tabs.')
    } else console.log('Standalone report only. No auction window on this toolkit.')
    await scan.waitFor()
    await page.screenshot({ path: join(stage, 'ready.png') })
    await clickLabel(scan)
    await scene.getByText('Stop', { exact: true }).waitFor()
    await scene.getByText(/^Quick Scan \d+\/[1-9]\d*$/).waitFor()
    await page.screenshot({ path: join(stage, 'scanning.png') })
    // While the background vendor search runs, its progress hides the result.
    const result = scene.getByText(/^Quick scan done: /)
    await page.locator('#interval').fill('5')
    for (let i = 0; i < 12 && !await result.isVisible(); i++) {
      await page.locator('#advance').click()
      await page.evaluate(() => window.ctView.idle())
      const error = await page.locator('#error').textContent()
      if (error) throw Error(error)
    }
    if (!await result.isVisible() || !await scan.isVisible()) throw Error('Missing Quick Scan result or button')
    await page.screenshot({ path: join(stage, 'result.png') })
    await page.locator('#resume').click()
    const [code] = await done
    if (code !== 0 || !output.includes('1 passed, 0 failed')) throw Error('Market replay failed')
    console.log(client + ' passed. Quick Scan, price, quantity, listing removal and unchanged balance verified.')
  } finally {
    if (run.exitCode == null && run.pid) run.kill()
    fs.writeFileSync(join(stage, 'checkthat.log'), output.replace(/http:\/\/127\.0\.0\.1:\S+/g, '[local session]'))
    await browser.close()
  }
}

replay(...process.argv.slice(2)).catch(error => {
  console.error(error.message.replace(/http:\/\/127\.0\.0\.1:\S+/g, '[local session]'))
  process.exitCode = 1
})
