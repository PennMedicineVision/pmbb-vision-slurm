#!/bin/bash
#SBATCH --job-name=array_job_explicit_dcm2niix

#SBATCH --partition=genoa-std-mem
#SBATCH --cpus-per-task=1
#SBATCH --time=00:20:00
#SBATCH --output=/vast/projects/witschey/pmbb-vision/logs/array_job_implicit_dcm2niix_dirlist_%A_%a.out
#SBATCH --error=/vast/projects/witschey/pmbb-vision/logs/array_job_implicit_dcm2niix_dirlist_%A_%a.err
#SBATCH --array=1-10

# Pass in array at command line due to limits on numbers of tasks per job
#module load dcmtk 2> /dev/null
#module load c3d 2> /dev/null

dcmtk=/vast/projects/witschey/pmbb-vision/pkg/dcmtk-3.7.1-linux-x86_64/bin
export DCMDICTPATH=/vast/projects/witschey/pmbb-vision/pkg/dcmtk-3.7.1-linux-x86_64/share/dcmtk-3.7.1/dicom.dic
export DICOMTREEPATH=/vast/projects/witschey/pmbb-vision/pkg/dicom_tree

#SCRIPT_DIR=$( cd -- "$( dirname -- "${BASH_SOURCE[0]}" )" &> /dev/null && pwd )
SCRIPT_DIR=/vast/projects/witschey/pmbb-vision/pkg/pmbb-vision-slurm
#echo "Script Directory: $SCRIPT_DIR"

#module load miniconda3/25.5.1 
#conda activate /vast/projects/witschey/pmbb-vision/env/conda/dicom
#echo "Conda: $CONDA_DEFAULT_ENV"


logger () {
  d=$(date '+%Y-%m-%d %H:%M:%S')

  if [[ -v SLURM_JOB_ID ]]; then
    echo "$d array_job_implicit_dcm2niix_dirlist $1 $2 - SLURM=${SLURM_JOB_ID}_${SLURM_ARRAY_TASK_ID}"
  else
    echo "$d array_job_implicit_dcm2niix_dirlist $1 $2"
  fi

}

clean_str () {
  str="$1"	
  clean0="${str//[^a-zA-Z0-9-]/_}"
  clean1="${clean0//²/2}"  

  out1="${clean1//__/_}"
  out2="${out1//__/_}"
  out3="${out2//__/_}"

  echo $out3

}


get_tag_value () {
  val=`${dcmtk}/dcmdump +P $2 -s $1 | cut -d '[' -f2 | cut -d ']' -f1`

  if [[ "$val" == "" ]]; then
    val="NA"
  fi

  clean=`clean_str $val`
  echo $clean
}

usage() { echo "Usage: $0 [-q -h]"; exit 1; }

query=0
index=""
obase=""
temp=""
force=0

while getopts qhfi:o:t: flag
do
  case "${flag}" in
     q) query=1;;
     h) usage;;
     i) index="$OPTARG";;
     o) obase="$OPTARG";;
     t) temp="$OPTARG";;
     f) force=1;;
  esac
done

start_date=$(date '+%Y-%m-%d %H:%M:%S')
start_time=$(date +%s)

#echo "SLURM_JOB_ID: $SLURM_JOB_ID"
logger "INFO" "Initializing reconstruction"
logger "INFO" "Force overwrite: $force"


if [ ! -e "$index" ]; then
    logger "ERROR" "Index file not found at: $index"
    exit 1
fi

if [ ! -d "$obase" ]; then
    logger "ERROR" "Output directory does not exits: $odir"
    exit 2
fi

offset=3
if [[ -v SLURM_ARRAY_TASK_ID ]]; then
  offset=$((SLURM_ARRAY_TASK_ID + 1))
fi

if [ -v SLURM_ARRAY_TASK_ID_OFFSET ]; then
  offset=$((SLURM_ARRAY_TASK_ID+SLURM_ARRAY_TASK_ID_OFFSET+1))
fi



#echo "Offset $offset"

cat="cat $index"
if [ "$index" == "*.parquet" ]; then
  cat="parquet-tools csv $index"
fi



# Test directory to see if it has a zipfile or subdirectories
#   subdirectories should be filled with dicom files

dir=$($cat | head -n $offset | tail -n 1)
logger "INFO" "Input: $dir"

# get info from directory
# example dir name: /path/to/inputs/PMBBA123456789/2.24.1234567
study_uid=$(basename -- "$dir")
pmbbid=$(basename "$(dirname "$dir")")
d1=${pmbbid:4:4}
d2=${pmbbid:8:4}
dicomdir="$dir"

logger "INFO" "Attempt reconstruction for ID: ${pmbbid} Study: ${study_uid}"

tmpdir=""
# example zip filename
# /vast/projects/witschey/pmbb-vision/egress/A000/1000/PMBBA00010001234/1.2.3/1.2.3.zip
if find "$dir" -type f -iname "*.zip" -print -quit | grep -q .; then
  zipfile=$(find "$dir" -type f -iname "*.zip" -print -quit) 
  if [[ "$temp" == "" ]]; then
    tmpdir=$(mktemp -d)
  else
    tmpdir=$(mktemp -d --tmpdir=$temp)
  fi

  logger "INFO" "Using tempdir: $tmpdir"
  if [ ! -e "$tmpdir" ]; then
    logger "ERROR" "tmpdir not created at $tmpdir"
    exit 4
  fi

  logger "INFO" "Extracting $zipfile"
  unzip -q $zipfile -d $tmpdir
  logger "INFO" "Done Extracting."

  dicomdir="${tmpdir}/${d1}/${d2}/${pmbbid}/${study_uid}"
else
  logger "INFO" "Input not compressed"

fi

logger "INFO" "Dicom inputs in: $dicomdir"

#echo "Check 1" >&2


series=$(ls ${dicomdir})
#echo "All series: $series"

#echo "Check 2" >&2

source /vast/projects/witschey/pmbb-vision/env/venv/dicom/bin/activate

exists=$(find ${obase}/$d1/$d2/$pmbbid/*/${study_uid} -type d 2> /dev/null | wc -l)
logger "INFO" "Output already exists? $exists"
if [[ $exists -gt 0 ]]; then
  if (( force == 0 )); then
    logger "ERROR" "Output directory already exists, delete and rerun, or run with force option, -f"
    if [ -d "$tmpdir" ]; then
      rm -Rf $tmpdir
    fi
    exit 5
  else
    logger "INFO" "Overwriting existing output"
    old_out=$(find ${obase}/${d1}/${d2}/${pmbbid}/*/*${study_uid} -type d)

    logger "INFO" "Removing: ${old_out}"
    rm -Rf ${old_out}    
  fi
fi

#echo "Check 3" >&2
x=4

timestamp=""
acc="NA"
out_dir=""
for s in $series; do
    logger "INFO" "Examine series: $s"
    series_num="NA"
    nfiles=`find ${dicomdir}/$s -maxdepth 1 -type f -name "*.dcm" | wc -l`

    #echo "Check $x" >&2
    x=$((x+1))

    for f in $(find ${dicomdir}/${s}/ -name "*.dcm"); do 
        
        if [[ "$series_num" == "NA" ]]; then
	  series_num="FIXME"

          series_num=`get_tag_value $f "SeriesNumber"`
          series_desc=`get_tag_value $f "SeriesDescription"`
	  modality=`get_tag_value $f "Modality"`
          acc=`get_tag_value $f "AccessionNumber"`
          study_date=`get_tag_value $f "StudyDate"`
	  study_time=`get_tag_value $f "StudyTime"`
          study_desc=`get_tag_value $f "StudyDescription"`
	  timestamp="${study_date}${study_time}"
          manu=`get_tag_value $f "Manufacturer"`
	  #model=`get_tag_value $f "ManufacturerModelName"`
	  body=`get_tag_value $f "BodyPartExamined"`
	  #rows=`get_tag_value $f "Rows"`
	  #cols=`get_tag_value $f "Columns"`
	  #thick=`get_tag_value $f "SliceThickness"`
	  #res=`get_tag_value $f "PixelSpacing"`
          #itype=`get_tag_value $f "ImageType"`
          #pcode=`get_tag_value $f "ProcedureCodeSequence"`

	  
	  #${dcmtk}/dcmdump +P "Rows" +s $f
	  #${dcmtk}/dcmdump +P "Columns" +s $f
	  #${dcmtk}/dcmdump +P "ProcedureCodeSequence" +s $f

	  #echo $res
	  #echo $pcode

	  #echo "  Accession: $acc Modality: $modality"
          logger "ROW" ",$pmbbid,$acc,$study_uid,$study_date,$study_time,$study_desc,$body,$manu,$series_num,$series_desc,$modality,$nfiles,"
	fi
    done

  out_dir="${obase}/$d1/$d2/$pmbbid/${acc}/${study_uid}"

  if [[ "$modality" == "CT" || "$modality" == "MR" ]]; then

      if [ ! -e ${out_dir} ]; then
	logger "INFO" "Creating: ${out_dir}"
        mkdir -p ${out_dir}
      fi

      if (( nfiles >= 20 )); then
        logger "INFO" "Convert to nifti from $nfiles dicom files. Accession $acc Modality: $modality Series: $s"
        bash ${DICOMTREEPATH}/scripts/dicom_to_nii.sh -i ${dicomdir}/${s} -o ${out_dir} -m 20 -a ${pmbbid}_${acc}_${timestamp}
        logger "INFO" "Done with nifti conversion"
      fi

  else 
      if [[ "${modality}" == "SR" ]]; then

        if [ ! -e ${out_dir} ]; then
          mkdir -p ${out_dir}
        fi

        logger "INFO" "Convert SR to text. Accession $acc"
	nr=0
	for f in $(ls ${dicomdir}/${s}/*.dcm); do
	  r_json=$(printf "${out_dir}/${pmbbid}_${acc}_${timestamp}_report%03d.json" "$nr")
          r_text=$(printf "${out_dir}/${pmbbid}_${acc}_${timestamp}_report%03d.txt" "$nr")
          
	  ${dcmtk}/dcmdump +L +P "0040,A160" $f > $r_text
          sed -i 's/(0040,a160) UT \[//g' $r_text
          sed -i 's/\] # 2850, 1 TextValue//g' $r_text

	  nr=$((nr+1))
	done
      fi

  fi

  if [[ "$modality" != "CT" && "$modality" != "MR" && "$modality" != "SR" ]]; then
    logger "INFO" "Ignoring modality: $modality"
  fi

done

# remove study level json
if [ -d "${out_dir}" ]; then
  #touch ${out_dir}/version_2_0_0.txt	
  rm -f ${out_dir}/*.json
fi

if [ -d "${out_dir}" ]; then
  logger "INFO" "Searching ${out_dir} for sidecars"
  sidecars=$(find ${out_dir} -maxdepth 4 -type f -name "*series_tree.json")
  for s in $sidecars; do
    logger "INFO" "Adding version to $s"
    python ${SCRIPT_DIR}/add_json_tag.py -k Version -v 2.0 $s
  done
fi


logger "INFO" "Finished reconstruction for ID: ${pmbbid} Study: ${study_uid} Accession: $acc"

# cleanup temp directory if used
if [ -d "${tmpdir}" ]; then
  rm -Rf ${tmpdir}
fi

end_time=$(date +%s)
run_seconds=$((end_time - start_time))
runtime_hours=$(echo "scale=2; $run_seconds / 3600" | bc)

hours=$((run_seconds / 3600))
minutes=$(((run_seconds % 3600) / 60))
seconds=$((run_seconds % 60))

run_time=$(printf "%02d:%02d:%02d" ${hours} ${minutes} ${seconds})
logger "INFO" "Run time: $run_time"
logger "INFO" "End"

exit 0
