// SPDX-License-Identifier: GPL-2.0-only
// usage: node plan.mjs <jarvis lib dir> < book.json
// prints the device names Jarvis would give the enrolled devices, one per line.
import { readFileSync } from 'node:fs'
import { pathToFileURL } from 'node:url'
import { join } from 'node:path'

const libDir = process.argv[2]
const { planEnrollments } = await import(pathToFileURL(join(libDir, 'bridgeEnroll.js')).href)
const list = JSON.parse(readFileSync(0, 'utf8'))
const plan = planEnrollments(list, [])
for (const entry of plan.add) console.log(`${entry.id}\t${entry.name}`)
