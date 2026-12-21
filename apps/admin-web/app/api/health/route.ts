import { NextResponse } from "next/server";
export function GET() {
  return NextResponse.json({status:"ok", app:"aw-distribution", mode:"demo", databaseConnected:false}, {headers:{"Cache-Control":"no-store"}});
}
